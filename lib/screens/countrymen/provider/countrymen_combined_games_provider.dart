import 'package:chessever/providers/country_dropdown_provider.dart';
import 'package:chessever/repository/supabase/game/game_repository.dart';
import 'package:chessever/repository/supabase/game/games.dart';
import 'package:chessever/screens/tour_detail/games_tour/models/games_tour_model.dart';
import 'package:chessever/utils/country_utils.dart';
import 'package:chessever/widgets/game_filter/game_filter_model.dart';
import 'package:country_picker/country_picker.dart';
import 'package:flutter/foundation.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';

// --- State ---

class CountrymenCombinedGamesState {
  final List<GamesTourModel> games;
  final bool isLoading;
  final bool hasMore;
  final String? error;
  final Set<String> seenGameIds;
  final String? countryCode;
  final String? countryName;
  final String searchQuery; // Current search query
  final GameFilter filter; // Game filter settings
  final bool liveOnly; // Live pill toggle: hides finished games when true
  final List<DateTime> loadedDates; // Dates we've fully loaded
  final int dateOffset; // For date pagination

  /// No country could be resolved (the saved one failed to load and none was
  /// picked). A neutral state that asks for a country, never an error, and
  /// never set while the country is still resolving.
  final bool needsCountry;

  CountrymenCombinedGamesState({
    this.games = const [],
    this.isLoading = false,
    this.hasMore = true,
    this.error,
    this.seenGameIds = const {},
    this.countryCode,
    this.countryName,
    this.searchQuery = '',
    GameFilter? filter,
    this.liveOnly = false,
    this.loadedDates = const [],
    this.dateOffset = 0,
    this.needsCountry = false,
  }) : filter = filter ?? GameFilter();

  bool get isSearching => searchQuery.isNotEmpty;

  /// Get filtered games based on current filter settings
  /// Combines search results with filter settings (AND logic).
  /// When [liveOnly] is true, finished games are hidden.
  ///
  /// Upcoming (not-yet-started) games are only kept if they are scheduled for
  /// today; future-day pairings are hidden so the tab only shows games that
  /// are either in progress, finished, or about to start today.
  List<GamesTourModel> get filteredGames {
    var result = games.where(_isStartedOrToday).toList();
    if (filter.hasActiveFilters) {
      // Pass searchQuery for Color filter to work correctly
      result = GameFilterHelper.applyFilter(
        result,
        filter,
        playerNameQuery: searchQuery,
      );
    }
    if (liveOnly) {
      result = result.where(_isUnfinishedGame).toList();
    }
    return result;
  }

  CountrymenCombinedGamesState copyWith({
    List<GamesTourModel>? games,
    bool? isLoading,
    bool? hasMore,
    String? error,
    Set<String>? seenGameIds,
    String? countryCode,
    String? countryName,
    String? searchQuery,
    GameFilter? filter,
    bool? liveOnly,
    List<DateTime>? loadedDates,
    int? dateOffset,
    bool? needsCountry,
  }) {
    return CountrymenCombinedGamesState(
      games: games ?? this.games,
      isLoading: isLoading ?? this.isLoading,
      hasMore: hasMore ?? this.hasMore,
      error: error,
      seenGameIds: seenGameIds ?? this.seenGameIds,
      countryCode: countryCode ?? this.countryCode,
      countryName: countryName ?? this.countryName,
      searchQuery: searchQuery ?? this.searchQuery,
      filter: filter ?? this.filter,
      liveOnly: liveOnly ?? this.liveOnly,
      loadedDates: loadedDates ?? this.loadedDates,
      dateOffset: dateOffset ?? this.dateOffset,
      needsCountry: needsCountry ?? this.needsCountry,
    );
  }
}

// --- Provider ---

/// The country index can outlive a pairing correction. Only show or reopen
/// a game for a ranking when one of the two card players still matches.
bool countrymenGameIncludesFederation(Games game, String federation) {
  final players = game.players;
  if (players == null || players.length < 2) return false;
  return _matchesFederation(federation, players.first.fed, players[1].fed);
}

bool _matchesFederation(String federation, String white, String black) {
  final code = federation.trim().toUpperCase();
  return code.length == 3 &&
      (white.trim().toUpperCase() == code ||
          black.trim().toUpperCase() == code);
}

final countrymenCombinedGamesProvider = StateNotifierProvider.autoDispose<
  CountrymenCombinedGamesNotifier,
  CountrymenCombinedGamesState
>((ref) => CountrymenCombinedGamesNotifier(ref));

/// Ranking tabs and their boards share a feed per FIDE federation. Never
/// install a picker override here. A picker code can represent several
/// federations (GB, for example), and Countrymen can be open in another tab.
final rankingCountryGamesProvider = StateNotifierProvider.autoDispose.family<
  CountrymenCombinedGamesNotifier,
  CountrymenCombinedGamesState,
  String
>(
  (ref, federation) => CountrymenCombinedGamesNotifier(
    ref,
    federation: federation.trim().toUpperCase(),
  ),
);

AutoDisposeStateNotifierProvider<
  CountrymenCombinedGamesNotifier,
  CountrymenCombinedGamesState
>
countrymenGamesFor(String? federation) =>
    federation == null
        ? countrymenCombinedGamesProvider
        : rankingCountryGamesProvider(federation);

class CountrymenCombinedGamesNotifier
    extends StateNotifier<CountrymenCombinedGamesState> {
  final Ref _ref;
  final String? _federation;
  static const int _datesPerBatch = 3; // Load 3 days at a time

  // Cache available dates
  List<DateTime> _availableDates = [];
  bool _hasMoreDates = true;
  // Changing the query or filters can supersede an in-flight day load.
  int _request = 0;
  int _searchOffset = 0;

  CountrymenCombinedGamesNotifier(this._ref, {String? federation})
    : _federation = federation,
      super(CountrymenCombinedGamesState(isLoading: true)) {
    if (federation != null) {
      _loadInitialGames();
      return;
    }
    // Listen for country changes (temporary or persisted). Registered
    // before the first load so the country resolving on a cold start (the
    // saved country is read from disk) is never missed.
    _ref.listen<AsyncValue<Country>>(effectiveCountryProvider, (
      previous,
      next,
    ) {
      final prevCode = previous?.valueOrNull?.countryCode;
      final nextCode = next.valueOrNull?.countryCode;
      if (nextCode == null) {
        // The country could not be resolved at all: ask for one, calmly.
        if (!next.isLoading && state.countryCode == null) {
          state = state.copyWith(isLoading: false, needsCountry: true);
        }
        return;
      }
      if (prevCode == null) {
        // The country just resolved (cold load or deep link): this is the
        // initial load, unless one already ran for this country.
        if (state.countryCode != nextCode) _loadInitialGames();
        return;
      }
      if (prevCode != nextCode) {
        debugPrint('[CountrymenGames] Country changed: $prevCode -> $nextCode');
        refreshGames();
      }
    });

    _loadInitialGames();
  }

  Future<void> _loadInitialGames() async {
    try {
      final countryState =
          _federation == null ? _ref.read(effectiveCountryProvider) : null;
      final country = countryState?.valueOrNull;
      final countryCode = _federation ?? country?.countryCode;

      if (countryCode == null) {
        // Still resolving: stay loading; the listener starts the load once
        // the country arrives. Only a country that failed to resolve asks
        // the reader to pick one.
        if (countryState?.isLoading ?? false) return;
        state = state.copyWith(isLoading: false, needsCountry: true);
        return;
      }

      // Do not reinterpret a missing or ambiguous ranking code as an ISO
      // picker selection or fall back to a viewer's saved federation.
      if (_federation != null && !RegExp(r'^[A-Z]{3}$').hasMatch(countryCode)) {
        state = state.copyWith(isLoading: false, hasMore: false);
        return;
      }

      state = state.copyWith(
        countryCode: countryCode,
        countryName: country?.name,
        needsCountry: false,
      );

      // Reset pagination trackers
      _availableDates = [];
      _hasMoreDates = true;

      await _fetchNextDates(isInitial: true);
    } catch (e) {
      debugPrint('[CountrymenGames] Initial load error: $e');
      if (!mounted) return;
      state = state.copyWith(isLoading: false, error: e.toString());
    }
  }

  Future<void> loadMoreGames() async {
    if (state.isLoading || !state.hasMore) return;
    await _fetchNextDates(isInitial: false);
  }

  /// Refreshes can replace a pairing while an old live card is still mounted.
  /// Only remove the original row, never the result of a newer refresh.
  bool acceptLiveGame(GamesTourModel original, GamesTourModel latest) {
    final code = _federation;
    if (code == null ||
        identical(original, latest) ||
        _matchesFederation(
          code,
          latest.whitePlayer.federation,
          latest.blackPlayer.federation,
        )) {
      return true;
    }
    // Live cards read their current row during build.
    Future.microtask(() {
      if (!mounted || !state.games.any((game) => identical(game, original))) {
        return;
      }
      state = state.copyWith(
        games: state.games.where((game) => !identical(game, original)).toList(),
        seenGameIds: {...state.seenGameIds}
          ..remove(_generateDedupeKey(original)),
      );
    });
    return false;
  }

  Future<void> refreshGames() async {
    _currentSearchQuery = '';
    state = CountrymenCombinedGamesState(isLoading: true);
    await _loadInitialGames();
  }

  // Current search query for fresh queries
  String _currentSearchQuery = '';

  /// Search games with a query - queries fresh from Supabase
  Future<void> searchGames(String query) async {
    final trimmedQuery = query.trim();

    // If query is empty, go back to normal listing
    if (trimmedQuery.isEmpty) {
      await clearSearch();
      return;
    }

    // If same query, don't re-fetch
    if (trimmedQuery == _currentSearchQuery && state.games.isNotEmpty) {
      return;
    }

    _currentSearchQuery = trimmedQuery;

    // Reset pagination for new search
    _availableDates = [];
    _hasMoreDates = true;

    state = state.copyWith(
      isLoading: true,
      games: [],
      seenGameIds: {},
      loadedDates: [],
      dateOffset: 0,
      hasMore: true,
      searchQuery: trimmedQuery,
      error: null,
    );

    await _fetchSearchResults(isInitial: true);
  }

  /// Clear search and go back to normal listing
  Future<void> clearSearch() async {
    if (_currentSearchQuery.isEmpty && !state.isSearching) return;

    _currentSearchQuery = '';
    _availableDates = [];
    _hasMoreDates = true;

    state = state.copyWith(
      isLoading: true,
      games: [],
      seenGameIds: {},
      loadedDates: [],
      dateOffset: 0,
      hasMore: true,
      searchQuery: '',
      error: null,
    );

    await _fetchNextDates(isInitial: true);
  }

  /// Fetch search results from Supabase
  /// Uses large batch sizes to ensure all matching games can be displayed
  static const int _searchBatchSize = 500;

  Future<void> _fetchSearchResults({required bool isInitial}) async {
    if (!mounted) return;
    final request = ++_request;

    final countryCode = state.countryCode;
    final query = _currentSearchQuery;

    if (countryCode == null || countryCode.isEmpty || query.isEmpty) {
      state = state.copyWith(isLoading: false, hasMore: false);
      return;
    }

    try {
      final gameRepo = _ref.read(gameRepositoryProvider);
      final fideCode = _federation ?? CountryUtils.toFideCode(countryCode);

      debugPrint(
        '[CountrymenSearch] Searching for "$query" in country $fideCode',
      );

      final games = await gameRepo.searchCountrymenGames(
        countryCode: fideCode,
        query: query,
        limit: _searchBatchSize,
        offset: isInitial ? 0 : _searchOffset,
      );
      if (!mounted || request != _request) return;
      _searchOffset = (isInitial ? 0 : _searchOffset) + games.length;

      final newGames = <GamesTourModel>[];
      final seenKeys = Set<String>.from(isInitial ? {} : state.seenGameIds);

      for (final game in games) {
        if (_federation != null &&
            !countrymenGameIncludesFederation(game, fideCode)) {
          continue;
        }
        final gameModel = GamesTourModel.fromGame(game);
        final key = _generateDedupeKey(gameModel);
        if (!seenKeys.contains(key)) {
          seenKeys.add(key);
          newGames.add(gameModel);
        }
      }

      newGames.sort(_compareByDateDesc);
      final allGames = isInitial ? newGames : [...state.games, ...newGames];

      if (!mounted) return;

      state = state.copyWith(
        games: allGames,
        isLoading: false,
        hasMore: games.length >= _searchBatchSize,
        seenGameIds: seenKeys,
      );
    } catch (e) {
      debugPrint('[CountrymenSearch] Error: $e');
      if (!mounted || request != _request) return;
      state = state.copyWith(isLoading: false, error: e.toString());
    }
  }

  /// Load more search results (for pagination)
  Future<void> loadMoreSearchResults() async {
    if (state.isLoading || !state.hasMore || !state.isSearching) return;
    state = state.copyWith(isLoading: true);
    await _fetchSearchResults(isInitial: false);
  }

  /// Main method: Fetch next batch of dates and their games
  Future<void> _fetchNextDates({required bool isInitial}) async {
    if (!mounted) return;
    final request = ++_request;

    state = state.copyWith(isLoading: true, error: null);

    try {
      final countryCode = state.countryCode;

      if (countryCode == null || countryCode.isEmpty) {
        state = state.copyWith(
          isLoading: false,
          hasMore: false,
          needsCountry: true,
        );
        return;
      }

      final gameRepo = _ref.read(gameRepositoryProvider);
      final fideCode = _federation ?? CountryUtils.toFideCode(countryCode);

      final dateOffset = isInitial ? 0 : state.dateOffset;
      final needed = dateOffset + _datesPerBatch;

      while (_availableDates.length < needed && _hasMoreDates) {
        final remaining = needed - _availableDates.length;
        final moreDates = await gameRepo.getDistinctDatesForCountry(
          countryCode: fideCode,
          limit: remaining,
          before: _availableDates.isEmpty ? null : _availableDates.last,
        );
        if (!mounted || request != _request) return;
        if (moreDates.isEmpty) {
          _hasMoreDates = false;
          break;
        }
        _availableDates.addAll(moreDates);
        if (moreDates.length < remaining) {
          _hasMoreDates = false;
        }
      }

      debugPrint(
        '[CountrymenGames] Got ${_availableDates.length} available dates',
      );

      final datesToLoad =
          _availableDates.skip(dateOffset).take(_datesPerBatch).toList();

      if (datesToLoad.isEmpty) {
        state = state.copyWith(isLoading: false, hasMore: false);
        return;
      }

      await _loadGamesForDates(
        request: request,
        dates: datesToLoad,
        fideCode: fideCode,
        isInitial: isInitial,
        dateOffset: dateOffset,
      );
    } catch (e) {
      debugPrint('[CountrymenGames] Fetch error: $e');
      if (!mounted || request != _request) return;
      state = state.copyWith(isLoading: false, error: e.toString());
    }
  }

  /// Load ALL games for the specified dates
  Future<void> _loadGamesForDates({
    required int request,
    required List<DateTime> dates,
    required String fideCode,
    required bool isInitial,
    required int dateOffset,
  }) async {
    final gameRepo = _ref.read(gameRepositoryProvider);
    final newGames = <GamesTourModel>[];
    final seenKeys = Set<String>.from(isInitial ? {} : state.seenGameIds);
    final loadedDates = List<DateTime>.from(isInitial ? [] : state.loadedDates);

    // The day query supports a single code. A family is matched locally by
    // GameFilterHelper, like the other multi-value filters.
    final eco = state.filter.eco.isFamily ? null : state.filter.eco.code;
    final dayPages = await Future.wait([
      for (final date in dates)
        gameRepo.getGamesByCountryAndDate(
          countryCode: fideCode,
          date: date,
          eco: eco,
        ),
    ]);
    if (!mounted || request != _request) return;

    for (var i = 0; i < dates.length; i++) {
      final date = dates[i];
      final dayGames = dayPages[i];
      debugPrint(
        '[CountrymenGames] Got ${dayGames.length} games for ${date.toString().split(' ')[0]}',
      );

      for (final game in dayGames) {
        if (_federation != null &&
            !countrymenGameIncludesFederation(game, fideCode)) {
          continue;
        }
        final gameModel = GamesTourModel.fromGame(game);
        final key = _generateDedupeKey(gameModel);
        if (!seenKeys.contains(key)) {
          seenKeys.add(key);
          newGames.add(gameModel);
        }
      }

      loadedDates.add(date);
    }

    // Sort by date descending, then by ELO
    newGames.sort(_compareByDateDesc);

    final allGames = isInitial ? newGames : [...state.games, ...newGames];
    final newDateOffset = dateOffset + dates.length;
    final hasMore = newDateOffset < _availableDates.length || _hasMoreDates;

    debugPrint(
      '[CountrymenGames] Total games: ${allGames.length}, dates loaded: ${loadedDates.length}, hasMore: $hasMore',
    );

    if (!mounted) return;

    state = state.copyWith(
      games: allGames,
      isLoading: false,
      hasMore: hasMore,
      seenGameIds: seenKeys,
      loadedDates: loadedDates,
      dateOffset: newDateOffset,
    );
  }

  /// Generate a dedupe key based on game content, not IDs.
  /// Uses: sorted player names + date + result
  String _generateDedupeKey(GamesTourModel game) {
    // Normalize player names: lowercase, trim, remove extra spaces
    final white = _normalizePlayerName(game.whitePlayer.name);
    final black = _normalizePlayerName(game.blackPlayer.name);

    // Sort players alphabetically so Carlsen|Caruana == Caruana|Carlsen
    // This handles reversed board orientation between sources
    final players = [white, black]..sort();

    // Use date if available
    final date =
        game.lastMoveTime != null
            ? '${game.lastMoveTime!.year}-${game.lastMoveTime!.month.toString().padLeft(2, '0')}-${game.lastMoveTime!.day.toString().padLeft(2, '0')}'
            : 'unknown';

    final result = game.gameStatus.displayText;

    return '${players[0]}|${players[1]}|$date|$result';
  }

  /// Normalize player name for deduplication.
  /// Handles variations like "Carlsen, Magnus" vs "Magnus Carlsen"
  String _normalizePlayerName(String name) {
    // Lowercase and trim
    var normalized = name.toLowerCase().trim();

    // Remove extra whitespace
    normalized = normalized.replaceAll(RegExp(r'\s+'), ' ');

    // If name contains comma (e.g., "Carlsen, Magnus"), normalize to "magnus carlsen"
    if (normalized.contains(',')) {
      final parts = normalized.split(',').map((p) => p.trim()).toList();
      if (parts.length == 2) {
        // Swap order: "Last, First" -> "first last"
        normalized = '${parts[1]} ${parts[0]}';
      }
    }

    return normalized;
  }

  int _compareByDateDesc(GamesTourModel a, GamesTourModel b) {
    final aDayKey = _dayKeyForGame(a);
    final bDayKey = _dayKeyForGame(b);
    final dayCompare = bDayKey.compareTo(aDayKey);
    if (dayCompare != 0) {
      return dayCompare;
    }

    // Secondary sort: by event average ELO (highest first)
    final aAvgElo = a.avgElo ?? 0;
    final bAvgElo = b.avgElo ?? 0;
    if (aAvgElo != bAvgElo) return bAvgElo.compareTo(aAvgElo);

    // Tertiary sort: by board number (lowest first, Board 1 ahead of Board 8)
    final aBoard = a.boardNr ?? 999;
    final bBoard = b.boardNr ?? 999;
    if (aBoard != bBoard) return aBoard.compareTo(bBoard);

    final aTime = a.lastMoveTime ?? DateTime(1900);
    final bTime = b.lastMoveTime ?? DateTime(1900);
    final timeCompare = bTime.compareTo(aTime);
    if (timeCompare != 0) {
      return timeCompare;
    }

    return b.cardElo.compareTo(a.cardElo);
  }

  String _dayKeyForGame(GamesTourModel game) {
    final date = game.lastMoveTime;
    if (date == null) {
      return '0000-00-00';
    }
    return _formatDateKey(date);
  }

  String _formatDateKey(DateTime date) {
    final year = date.year.toString().padLeft(4, '0');
    final month = date.month.toString().padLeft(2, '0');
    final day = date.day.toString().padLeft(2, '0');
    return '$year-$month-$day';
  }

  /// Apply a new filter to the games
  void applyFilter(GameFilter filter) {
    debugPrint(
      '[CountrymenGames] Applying filter: result=${filter.result}, color=${filter.color}, timeControl=${filter.timeControl}, eco=${filter.eco.code}',
    );
    final ecoChanged = filter.eco != state.filter.eco;
    state = state.copyWith(filter: filter);

    // Search applies ECO locally. Only date pages filter it server-side.
    if (ecoChanged && !state.isSearching) {
      _availableDates = [];
      _hasMoreDates = true;
      state = state.copyWith(
        games: [],
        seenGameIds: {},
        loadedDates: [],
        dateOffset: 0,
        hasMore: true,
        isLoading: true,
      );
      _fetchNextDates(isInitial: true);
    }
  }

  /// Clear all filters
  void clearFilter() {
    debugPrint('[CountrymenGames] Clearing filter');
    setLiveOnly(false);
    applyFilter(GameFilter.defaultFilter());
  }

  /// Toggle the Live-only pill. When true, finished games are hidden.
  void setLiveOnly(bool value) {
    if (state.liveOnly == value) return;
    debugPrint('[CountrymenGames] liveOnly -> $value');
    state = state.copyWith(liveOnly: value);
  }
}

/// A game counts as "live" for the countrymen pane only if it is unfinished
/// AND belongs to today. Broadcasts routinely leave finished games with a
/// null / '*' status (no result stamped), so a purely status-based check
/// treats games that actually ended on a previous day as live forever. Those
/// stale rows were leaking into today's live count / live filter, mixing
/// "yesterday's leftover games" into today. Gating on the day removes them.
bool _isUnfinishedGame(GamesTourModel game) {
  return !game.effectiveGameStatus.isFinished && isCountrymenGameToday(game);
}

/// True when the game's bucket day (PGN date → last-move day → pairing day)
/// is the local calendar today.
bool isCountrymenGameToday(GamesTourModel game) {
  final bucket = game.bucketDate;
  if (bucket == null) return false;
  final now = DateTime.now();
  final local = bucket.toLocal();
  return local.year == now.year &&
      local.month == now.month &&
      local.day == now.day;
}

bool _isStartedOrToday(GamesTourModel game) {
  if (game.hasStarted) return true;
  return isCountrymenGameToday(game);
}
