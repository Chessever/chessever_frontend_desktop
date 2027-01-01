import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';

import 'package:chessever/repository/gamebase/gamebase_repository.dart';
import 'package:chessever/screens/gamebase/models/gamebase_player.dart';
import 'package:chessever/screens/library/providers/gamebase_database_games_provider.dart';
import 'package:chessever/screens/tour_detail/games_tour/models/games_tour_model.dart';

/// Search of the ChessEver database by player identity (Trello #1532).
///
/// The plain search box asks `GET /api/search` for games whose stored names
/// match the text. That misses players whose games carry short PGN names
/// ("Karpov, Ana") and buries retired players behind active namesakes. This
/// search is anchored on a Gamebase player id instead and reads
/// `GET /api/player/{id}/games`, which filters by identity, opponent,
/// colour, dates, result, ECO and time control on indexed columns and
/// returns canonical player names.
///
/// Two filters run on the client, over the player's games, never on the
/// server: event text and opening names. The server's event filter is an
/// `ILIKE '%…%'` that the planner can combine with the event trigram index
/// instead of the player index; with a player it measured 7.4 s on
/// production (gamebase docs/research/head-to-head-advanced-search-2026-12-16).
/// The player's games are a few thousand rows at most, so they are read in
/// pages and filtered here.

/// Which side Player A played.
enum DatabaseSearchColor { any, white, black }

/// The result, from Player A's side.
enum DatabaseSearchResult { any, playerWins, opponentWins, draw, decisive }

enum DatabaseSearchTimeControl { any, classical, rapid, blitz, online }

/// Which games of a pair are shown and counted.
enum DatabaseSearchVariant { all, standard, chess960 }

final RegExp _chess960EventPattern = RegExp(
  r'freestyle|fischer\s*random|fischerandom|chess\s*960|\b960\b|\b9lx\b'
  r'|(weissenhaus|paris|las vegas) play-in|\b(FRD|DFRC|FRC)\b',
  caseSensitive: false,
);

/// Whether a Gamebase game row is Chess960.
///
/// The rows do not say so yet, so it is read from the event's name, and only
/// for games without an opening code: Freestyle events play standard games
/// too. Once the server sends `variant` on every row, this is the one place
/// to change.
bool isChess960Row(Map<String, dynamic> row) {
  final eco = row['eco']?.toString().trim() ?? '';
  if (eco.isNotEmpty && eco != '?') return false;
  return [row['event'], row['canonicalEvent']].any(
    (name) => name != null && _chess960EventPattern.hasMatch(name.toString()),
  );
}

/// A Gamebase player picked for the search. Only [id] reaches the server and
/// the address; the rest is display data, absent until it is looked up when
/// the search is reopened from a link.
@immutable
class DatabaseSearchPlayer {
  const DatabaseSearchPlayer({
    required this.id,
    this.name,
    this.title,
    this.federation,
    this.rating,
  });

  factory DatabaseSearchPlayer.fromGamebase(GamebasePlayer player) =>
      DatabaseSearchPlayer(
        id: player.id,
        name: player.displayName,
        title: _blankToNull(player.title),
        federation: _blankToNull(player.fed),
        rating: player.ratingClassical ?? player.highestRating,
      );

  final String id;
  final String? name;
  final String? title;
  final String? federation;
  final int? rating;

  bool get isResolved => name != null && name!.trim().isNotEmpty;

  String get label => isResolved ? name!.trim() : 'Player';

  @override
  bool operator ==(Object other) =>
      other is DatabaseSearchPlayer &&
      other.id == id &&
      other.name == name &&
      other.title == title &&
      other.federation == federation &&
      other.rating == rating;

  @override
  int get hashCode => Object.hash(id, name, title, federation, rating);
}

String? _blankToNull(String? value) {
  final trimmed = value?.trim();
  return trimmed == null || trimmed.isEmpty ? null : trimmed;
}

final RegExp _uuidPattern = RegExp(
  r'^[0-9a-fA-F]{8}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{12}$',
);

/// ECO codes, prefixes, ranges and lists the server reads as index ranges
/// (`B`, `B9`, `B90`, `D30-D42`, `C60,C65`). Anything else is an opening
/// name and is matched on the client.
final RegExp _ecoPattern = RegExp(
  r'^[A-E](\d{1,2})?(\s*[-+,]\s*[A-E](\d{1,2})?)*$',
);

/// The advanced search of the ChessEver database. Active once it has a
/// [player]; every other field narrows that player's games.
@immutable
class DatabaseGameSearch {
  const DatabaseGameSearch({
    this.player,
    this.opponent,
    this.color = DatabaseSearchColor.any,
    this.yearFrom,
    this.yearTo,
    this.event = '',
    this.result = DatabaseSearchResult.any,
    this.eco = '',
    this.timeControl = DatabaseSearchTimeControl.any,
    this.variant = DatabaseSearchVariant.all,
  });

  static const DatabaseGameSearch empty = DatabaseGameSearch();

  /// Oldest and newest year a year field accepts.
  static const int minYear = 1475;
  static int get maxYear => DateTime.now().year + 1;

  final DatabaseSearchPlayer? player;
  final DatabaseSearchPlayer? opponent;
  final DatabaseSearchColor color;
  final int? yearFrom;
  final int? yearTo;
  final String event;
  final DatabaseSearchResult result;
  final String eco;
  final DatabaseSearchTimeControl timeControl;

  /// Standard or Chess960 only, for a pair. The pair's games are read whole,
  /// so this picks from them and is not part of [queryKey].
  final DatabaseSearchVariant variant;

  bool get isActive => player != null;
  bool get hasOpponent => opponent != null;

  /// The ECO filter the server applies, when [eco] is a code, prefix, range
  /// or list.
  String? get ecoCode {
    final value = eco.trim().toUpperCase();
    if (value.isEmpty || !_ecoPattern.hasMatch(value)) return null;
    return value.replaceAll(RegExp(r'\s+'), '');
  }

  /// The opening name matched on the client, when [eco] is not a code.
  String? get openingName {
    final value = eco.trim();
    if (value.isEmpty || ecoCode != null) return null;
    return value;
  }

  String? get eventText {
    final value = event.trim();
    return value.isEmpty ? null : value;
  }

  /// True when some rows the server returns are dropped here, so a page can
  /// hold fewer matches than it read.
  bool get filtersOnClient =>
      eventText != null ||
      openingName != null ||
      result == DatabaseSearchResult.decisive;

  DatabaseGameSearch copyWith({
    DatabaseSearchPlayer? player,
    DatabaseSearchPlayer? opponent,
    bool clearOpponent = false,
    DatabaseSearchColor? color,
    int? yearFrom,
    bool clearYearFrom = false,
    int? yearTo,
    bool clearYearTo = false,
    String? event,
    DatabaseSearchResult? result,
    String? eco,
    DatabaseSearchTimeControl? timeControl,
    DatabaseSearchVariant? variant,
  }) {
    return DatabaseGameSearch(
      player: player ?? this.player,
      opponent: clearOpponent ? null : (opponent ?? this.opponent),
      color: color ?? this.color,
      yearFrom: clearYearFrom ? null : (yearFrom ?? this.yearFrom),
      yearTo: clearYearTo ? null : (yearTo ?? this.yearTo),
      event: event ?? this.event,
      result: result ?? this.result,
      eco: eco ?? this.eco,
      timeControl: timeControl ?? this.timeControl,
      variant: variant ?? this.variant,
    );
  }

  /// The same search with its years in order and blank text trimmed.
  DatabaseGameSearch normalized() {
    var from = yearFrom;
    var to = yearTo;
    if (from != null && to != null && from > to) {
      final swap = from;
      from = to;
      to = swap;
    }
    final rival = opponent?.id == player?.id ? null : opponent;
    return DatabaseGameSearch(
      player: player,
      opponent: rival,
      color: color,
      yearFrom: from,
      yearTo: to,
      event: event.trim(),
      result: result,
      eco: eco.trim(),
      timeControl: timeControl,
      variant: rival == null ? DatabaseSearchVariant.all : variant,
    );
  }

  /// Query parameters of `GET /api/player/{player}/games`, paging aside.
  ///
  /// Never carries `event`, `opening` or `q`: those are free-text `ILIKE`
  /// filters the server must not combine with a player (see the file
  /// comment). They are applied by [matchesRow].
  Map<String, Object> playerGamesParams() {
    final params = <String, Object>{
      'color': switch (color) {
        DatabaseSearchColor.any => 'all',
        DatabaseSearchColor.white => 'white',
        DatabaseSearchColor.black => 'black',
      },
    };
    if (opponent case final opponent?) params['opponentId'] = opponent.id;
    if (yearFrom case final from?) params['dateFrom'] = _yearStart(from);
    // The server's dateTo is exclusive.
    if (yearTo case final to?) params['dateTo'] = _yearStart(to + 1);
    switch (result) {
      case DatabaseSearchResult.playerWins:
        params['outcome'] = 'win';
      case DatabaseSearchResult.opponentWins:
        params['outcome'] = 'loss';
      case DatabaseSearchResult.draw:
        params['outcome'] = 'draw';
      case DatabaseSearchResult.any || DatabaseSearchResult.decisive:
        break;
    }
    if (ecoCode case final code?) params['eco'] = code;
    switch (timeControl) {
      case DatabaseSearchTimeControl.any:
        break;
      case DatabaseSearchTimeControl.online:
        params['isOnline'] = true;
      case DatabaseSearchTimeControl.classical:
      case DatabaseSearchTimeControl.rapid:
      case DatabaseSearchTimeControl.blitz:
        params['timeControl'] = timeControl.name.toUpperCase();
        // Online games are often stored as classical; these mean over the
        // board.
        params['isOnline'] = false;
    }
    return params;
  }

  /// Whether a row the server returned passes the client-side filters.
  bool matchesRow(Map<String, dynamic> row) {
    if (result == DatabaseSearchResult.decisive) {
      final raw = (row['result']?.toString() ?? '').trim().toUpperCase();
      if (raw == 'D' || raw == '1/2-1/2' || raw == '½-½') return false;
      if (raw.isEmpty || raw == '*' || raw == 'ONGOING') return false;
    }
    if (eventText case final text?) {
      final needle = _fold(text);
      final haystack = _fold(
        [
          row['event'],
          row['canonicalEvent'],
          row['site'],
        ].whereType<Object>().join(' '),
      );
      if (!haystack.contains(needle)) return false;
    }
    if (openingName case final text?) {
      final needle = _fold(text);
      final haystack = _fold(
        [row['opening'], row['variation']].whereType<Object>().join(' '),
      );
      if (!haystack.contains(needle)) return false;
    }
    return true;
  }

  /// The address form: `player`, `opponent`, `color`, `from`, `to`, `event`,
  /// `result`, `eco`, `tc`, `variant`. Player names are not part of it; a reopened
  /// search looks them up.
  Map<String, String> toQueryParameters() {
    final player = this.player;
    if (player == null) return const <String, String>{};
    final opponent = this.opponent;
    return <String, String>{
      'player': player.id,
      if (opponent != null) 'opponent': opponent.id,
      if (color != DatabaseSearchColor.any) 'color': color.name,
      if (yearFrom case final from?) 'from': '$from',
      if (yearTo case final to?) 'to': '$to',
      if (eventText case final event?) 'event': event,
      if (result != DatabaseSearchResult.any) 'result': _resultSlug(result),
      if (eco.trim().isNotEmpty) 'eco': eco.trim(),
      if (timeControl != DatabaseSearchTimeControl.any) 'tc': timeControl.name,
      if (variant != DatabaseSearchVariant.all) 'variant': variant.name,
    };
  }

  /// Reads the address form. Unknown values are dropped; a search without a
  /// valid `player` id is [empty].
  static DatabaseGameSearch fromQueryParameters(Map<String, String> query) {
    final playerId = query['player']?.trim() ?? '';
    if (!_uuidPattern.hasMatch(playerId)) return empty;
    final opponentId = query['opponent']?.trim() ?? '';
    return DatabaseGameSearch(
      player: DatabaseSearchPlayer(id: playerId.toLowerCase()),
      opponent:
          _uuidPattern.hasMatch(opponentId) &&
                  opponentId.toLowerCase() != playerId.toLowerCase()
              ? DatabaseSearchPlayer(id: opponentId.toLowerCase())
              : null,
      color:
          DatabaseSearchColor.values
              .where((value) => value.name == query['color'])
              .firstOrNull ??
          DatabaseSearchColor.any,
      yearFrom: _parseYear(query['from']),
      yearTo: _parseYear(query['to']),
      event: _capText(query['event']),
      result:
          DatabaseSearchResult.values
              .where((value) => _resultSlug(value) == query['result'])
              .firstOrNull ??
          DatabaseSearchResult.any,
      eco: _capText(query['eco']),
      timeControl:
          DatabaseSearchTimeControl.values
              .where((value) => value.name == query['tc'])
              .firstOrNull ??
          DatabaseSearchTimeControl.any,
      variant:
          DatabaseSearchVariant.values
              .where((value) => value.name == query['variant'])
              .firstOrNull ??
          DatabaseSearchVariant.all,
    ).normalized();
  }

  /// A stable key of what the server and the client filters read (names
  /// and [variant] excluded), so resolving a name or switching between
  /// standard and Chess960 never reloads the games.
  String get queryKey {
    final params = {...toQueryParameters()}..remove('variant');
    final keys = params.keys.toList()..sort();
    return Uri(
      queryParameters: {for (final key in keys) key: params[key]!},
    ).query;
  }

  /// Whether every field but the players is at its default.
  bool get hasOnlyPlayers =>
      color == DatabaseSearchColor.any &&
      yearFrom == null &&
      yearTo == null &&
      eventText == null &&
      result == DatabaseSearchResult.any &&
      eco.trim().isEmpty &&
      timeControl == DatabaseSearchTimeControl.any &&
      variant == DatabaseSearchVariant.all;

  @override
  bool operator ==(Object other) =>
      other is DatabaseGameSearch &&
      other.player == player &&
      other.opponent == opponent &&
      other.color == color &&
      other.yearFrom == yearFrom &&
      other.yearTo == yearTo &&
      other.event == event &&
      other.result == result &&
      other.eco == eco &&
      other.timeControl == timeControl &&
      other.variant == variant;

  @override
  int get hashCode => Object.hash(
    player,
    opponent,
    color,
    yearFrom,
    yearTo,
    event,
    result,
    eco,
    timeControl,
    variant,
  );
}

String _yearStart(int year) => '${year.toString().padLeft(4, '0')}-01-01';

String _resultSlug(DatabaseSearchResult result) => switch (result) {
  DatabaseSearchResult.any => 'any',
  DatabaseSearchResult.playerWins => 'win',
  DatabaseSearchResult.opponentWins => 'loss',
  DatabaseSearchResult.draw => 'draw',
  DatabaseSearchResult.decisive => 'decisive',
};

int? _parseYear(String? raw) {
  final year = int.tryParse(raw?.trim() ?? '');
  if (year == null) return null;
  if (year < DatabaseGameSearch.minYear || year > DatabaseGameSearch.maxYear) {
    return null;
  }
  return year;
}

String _capText(String? raw) {
  final value = (raw ?? '').trim();
  return value.length > 80 ? value.substring(0, 80) : value;
}

String _fold(String value) =>
    value.toLowerCase().replaceAll(RegExp(r'\s+'), ' ');

/// One removable chip of an active search.
enum DatabaseSearchField {
  player,
  opponent,
  color,
  years,
  event,
  result,
  eco,
  timeControl,
}

/// The chips that show an active search, in reading order.
List<({DatabaseSearchField field, String label})> databaseSearchChips(
  DatabaseGameSearch search,
) {
  final player = search.player;
  if (player == null) return const [];
  final playerName = player.label;
  final opponentName = search.opponent?.label;
  final from = search.yearFrom;
  final to = search.yearTo;
  return [
    (field: DatabaseSearchField.player, label: playerName),
    if (opponentName != null)
      (field: DatabaseSearchField.opponent, label: 'vs $opponentName'),
    if (search.color != DatabaseSearchColor.any)
      (
        field: DatabaseSearchField.color,
        label:
            search.color == DatabaseSearchColor.white ? 'As White' : 'As Black',
      ),
    if (from != null || to != null)
      (
        field: DatabaseSearchField.years,
        label:
            from != null && to != null
                ? (from == to ? '$from' : '$from–$to')
                : from != null
                ? 'From $from'
                : 'Until $to',
      ),
    if (search.eventText case final event?)
      (field: DatabaseSearchField.event, label: 'Event: $event'),
    if (search.result != DatabaseSearchResult.any)
      (
        field: DatabaseSearchField.result,
        label: databaseSearchResultLabel(search.result, search),
      ),
    if (search.eco.trim().isNotEmpty)
      (
        field: DatabaseSearchField.eco,
        label:
            search.ecoCode != null
                ? 'ECO ${search.ecoCode}'
                : 'Opening: ${search.eco.trim()}',
      ),
    if (search.timeControl != DatabaseSearchTimeControl.any)
      (
        field: DatabaseSearchField.timeControl,
        label: databaseSearchTimeControlLabel(search.timeControl),
      ),
  ];
}

/// The search without [field]. Removing the player ends the search.
DatabaseGameSearch databaseSearchWithout(
  DatabaseGameSearch search,
  DatabaseSearchField field,
) {
  return switch (field) {
    DatabaseSearchField.player => DatabaseGameSearch.empty,
    DatabaseSearchField.opponent => search.copyWith(clearOpponent: true),
    DatabaseSearchField.color => search.copyWith(
      color: DatabaseSearchColor.any,
    ),
    DatabaseSearchField.years => search.copyWith(
      clearYearFrom: true,
      clearYearTo: true,
    ),
    DatabaseSearchField.event => search.copyWith(event: ''),
    DatabaseSearchField.result => search.copyWith(
      result: DatabaseSearchResult.any,
    ),
    DatabaseSearchField.eco => search.copyWith(eco: ''),
    DatabaseSearchField.timeControl => search.copyWith(
      timeControl: DatabaseSearchTimeControl.any,
    ),
  };
}

String databaseSearchResultLabel(
  DatabaseSearchResult result,
  DatabaseGameSearch search,
) {
  String surname(DatabaseSearchPlayer? player, String fallback) {
    if (player == null || !player.isResolved) return fallback;
    final parts = player.name!.trim().split(RegExp(r'\s+'));
    return parts.last;
  }

  return switch (result) {
    DatabaseSearchResult.any => 'Any result',
    DatabaseSearchResult.playerWins =>
      '${surname(search.player, 'Player')} wins',
    DatabaseSearchResult.opponentWins =>
      '${surname(search.opponent, 'Opponent')} wins',
    DatabaseSearchResult.draw => 'Draw',
    DatabaseSearchResult.decisive => 'Decisive',
  };
}

String databaseSearchTimeControlLabel(DatabaseSearchTimeControl value) =>
    switch (value) {
      DatabaseSearchTimeControl.any => 'Any time control',
      DatabaseSearchTimeControl.classical => 'Classical',
      DatabaseSearchTimeControl.rapid => 'Rapid',
      DatabaseSearchTimeControl.blitz => 'Blitz',
      DatabaseSearchTimeControl.online => 'Online',
    };

/// Player A's score against the opponent over [games]: wins, draws and the
/// opponent's wins. Unfinished games and rows Player A is not on are left
/// out.
@immutable
class DatabaseSearchScore {
  const DatabaseSearchScore({
    required this.wins,
    required this.draws,
    required this.losses,
  });

  final int wins;
  final int draws;
  final int losses;

  int get games => wins + draws + losses;

  @override
  bool operator ==(Object other) =>
      other is DatabaseSearchScore &&
      other.wins == wins &&
      other.draws == draws &&
      other.losses == losses;

  @override
  int get hashCode => Object.hash(wins, draws, losses);

  @override
  String toString() => 'DatabaseSearchScore(+$wins =$draws -$losses)';
}

/// Whether [loaded] holds both standard and Chess960 games, so that choosing
/// between them means something.
bool databaseSearchHasVariants(
  DatabaseGameSearch search,
  DatabaseGamesPaginationState loaded,
) =>
    search.hasOpponent &&
    loaded.chess960GameIds.isNotEmpty &&
    loaded.chess960GameIds.length < loaded.games.length;

/// [loaded] with only the games of the search's [DatabaseGameSearch.variant].
/// The list, the count and the score all read this one.
DatabaseGamesPaginationState databaseSearchShownGames(
  DatabaseGameSearch search,
  DatabaseGamesPaginationState loaded,
) {
  if (search.variant == DatabaseSearchVariant.all ||
      !databaseSearchHasVariants(search, loaded)) {
    return loaded;
  }
  final chess960 = search.variant == DatabaseSearchVariant.chess960;
  final games = [
    for (final game in loaded.games)
      if (loaded.chess960GameIds.contains(game.gameId) == chess960) game,
  ];
  return loaded.copyWith(
    games: games,
    totalCount: loaded.hasMore ? 0 : games.length,
    error: loaded.error,
  );
}

DatabaseSearchScore databaseSearchScore(
  String playerId,
  Iterable<GamesTourModel> games,
) {
  var wins = 0;
  var draws = 0;
  var losses = 0;
  for (final game in games) {
    final bool asWhite;
    if (game.whitePlayer.gamebasePlayerId == playerId) {
      asWhite = true;
    } else if (game.blackPlayer.gamebasePlayerId == playerId) {
      asWhite = false;
    } else {
      continue;
    }
    switch (game.gameStatus) {
      case GameStatus.draw:
        draws++;
      case GameStatus.whiteWins:
        asWhite ? wins++ : losses++;
      case GameStatus.blackWins:
        asWhite ? losses++ : wins++;
      case GameStatus.bothLost:
        losses++;
      case GameStatus.ongoing || GameStatus.unknown:
        break;
    }
  }
  return DatabaseSearchScore(wins: wins, draws: draws, losses: losses);
}

// ---------------------------------------------------------------------------
// State
// ---------------------------------------------------------------------------

/// The advanced search of each open ChessEver database tab. Read by the
/// browser address (`/databases/twic?player=…`) and written by the tab and
/// by an address that reopens it.
final databaseGameSearchByTabIdProvider =
    StateProvider<Map<String, DatabaseGameSearch>>(
      (_) => const <String, DatabaseGameSearch>{},
    );

void setDatabaseGameSearch(
  T Function<T>(ProviderListenable<T> provider) read,
  String tabId,
  DatabaseGameSearch search,
) {
  final next = search.normalized();
  read(databaseGameSearchByTabIdProvider.notifier).update((searches) {
    if (!next.isActive) {
      if (!searches.containsKey(tabId)) return searches;
      return {...searches}..remove(tabId);
    }
    if (searches[tabId] == next) return searches;
    return {...searches, tabId: next};
  });
}

/// The text of the plain search box as a player-name lookup, or null when
/// it should not be looked up: too short, a token query (`eco:B90`), or
/// without letters.
String? databasePlayerLookupKey(String raw) {
  final text = raw.trim().replaceAll(RegExp(r'\s+'), ' ');
  if (text.length < 3 || text.length > 40) return null;
  if (text.contains(':') || text.contains('"')) return null;
  if (!RegExp(r'[^\W\d_]', unicode: true).hasMatch(text)) return null;
  return text.toLowerCase();
}

const int kDatabasePlayerLookupSize = 6;

/// Players whose name matches a [databasePlayerLookupKey], best rated first
/// (`GET /api/player?name=`). One request per distinct text, kept for ten
/// minutes, so retyping or reopening never asks again.
final databasePlayerLookupProvider = FutureProvider.autoDispose
    .family<List<GamebasePlayer>, String>((ref, key) async {
      final link = ref.keepAlive();
      final expiry = Timer(const Duration(minutes: 10), link.close);
      ref.onDispose(expiry.cancel);
      try {
        return await ref
            .read(gamebaseRepositoryProvider)
            .getPlayers(name: key, pageSize: kDatabasePlayerLookupSize);
      } catch (_) {
        // A failed lookup is not kept.
        link.close();
        rethrow;
      }
    });

/// A player read by id, for a search reopened from its address.
final databaseSearchPlayerByIdProvider = FutureProvider.autoDispose
    .family<GamebasePlayer?, String>((ref, id) async {
      final link = ref.keepAlive();
      final expiry = Timer(const Duration(minutes: 10), link.close);
      ref.onDispose(expiry.cancel);
      return ref.read(gamebaseRepositoryProvider).getPlayerById(id);
    });

/// The games of an active search, by its [DatabaseGameSearch.queryKey].
final databaseGameSearchResultsProvider = StateNotifierProvider.autoDispose
    .family<DatabaseGameSearchNotifier, DatabaseGamesPaginationState, String>((
      ref,
      key,
    ) {
      return DatabaseGameSearchNotifier(
        ref,
        DatabaseGameSearch.fromQueryParameters(Uri.splitQueryString(key)),
      );
    });

/// Pages through `GET /api/player/{id}/games` for one search.
///
/// A search with an opponent reads every game of the pair (a few hundred at
/// most) so its score line is whole. One without stops at [_targetPerLoad]
/// new matches per load. Client-side filters may need several server pages
/// for one load; [_maxServerPagesPerLoad] caps that, and the next scroll
/// carries on.
class DatabaseGameSearchNotifier
    extends StateNotifier<DatabaseGamesPaginationState> {
  DatabaseGameSearchNotifier(this._ref, this.search)
    : super(const DatabaseGamesPaginationState(isLoading: true)) {
    if (search.isActive) {
      unawaited(loadNextPage(force: true));
    } else {
      state = const DatabaseGamesPaginationState(hasMore: false);
    }
  }

  final Ref _ref;
  final DatabaseGameSearch search;

  static const int _targetPerLoad = 40;
  static const int _maxServerPagesPerLoad = 8;

  /// Client-side filters read the player's games newest first; past this
  /// many pages (6,000 games) the search stops and says so
  /// ([DatabaseGamesPaginationState.totalCountIsEstimate]), so one search
  /// never walks a 20,000-game online career.
  static const int maxClientFilteredPages = 24;

  int _nextServerPage = 0;
  bool _serverHasMore = true;
  bool _busy = false;
  final Set<String> _seen = <String>{};
  final Set<String> _chess960 = <String>{};

  int get _serverPageSize {
    if (search.filtersOnClient) return 250;
    if (search.hasOpponent) return 250;
    return 50;
  }

  Future<void> loadNextPage({bool force = false}) async {
    if (!mounted || _busy) return;
    if (!force && (!state.hasMore || state.error != null)) return;
    final player = search.player;
    if (player == null || !_serverHasMore) return;
    _busy = true;
    state = state.copyWith(isLoading: true, error: null);
    final params = search.playerGamesParams();
    final repo = _ref.read(gamebaseRepositoryProvider);
    final found = <GamesTourModel>[];
    try {
      var pages = 0;
      while (_serverHasMore &&
          pages < _maxServerPagesPerLoad &&
          !_reachedScanLimit) {
        final response = await repo.getPlayerGames(
          playerId: player.id,
          color: params['color'] as String,
          opponentId: params['opponentId'] as String?,
          dateFrom: params['dateFrom'] as String?,
          dateTo: params['dateTo'] as String?,
          outcome: params['outcome'] as String?,
          eco: params['eco'] as String?,
          timeControl: params['timeControl'] as String?,
          isOnline: params['isOnline'] as bool?,
          pageNumber: _nextServerPage,
          pageSize: _serverPageSize,
        );
        if (!mounted) return;
        pages++;
        _nextServerPage++;
        final rows = _rowsOf(response);
        _serverHasMore = _hasMoreOf(response, rows.length);
        final kept = rows
            .where(search.matchesRow)
            .where((row) {
              final id = row['id']?.toString().trim() ?? '';
              return id.isNotEmpty && _seen.add(id);
            })
            .toList(growable: false);
        for (final row in kept) {
          if (isChess960Row(row)) _chess960.add(row['id'].toString().trim());
        }
        if (kept.isNotEmpty) {
          found.addAll(
            await gamebaseRowsToTourModels(
              _ref,
              kept,
              resolveGamebasePlayers: false,
            ),
          );
          if (!mounted) return;
        }
        if (!search.hasOpponent && found.length >= _targetPerLoad) break;
      }
      final games = [...state.games, ...found];
      final capped = _serverHasMore && _reachedScanLimit;
      state = DatabaseGamesPaginationState(
        games: games,
        currentPage: _nextServerPage,
        totalCount: _serverHasMore ? 0 : games.length,
        // True when the scan stopped at its limit with games left unread.
        totalCountIsEstimate: capped,
        isLoading: false,
        hasMore: _serverHasMore && !capped,
        chess960GameIds: {..._chess960},
      );
    } catch (error) {
      if (!mounted) return;
      state = state.copyWith(
        games: [...state.games, ...found],
        isLoading: false,
        error: error.toString(),
        chess960GameIds: {..._chess960},
      );
    } finally {
      _busy = false;
    }
  }

  bool get _reachedScanLimit =>
      search.filtersOnClient && _nextServerPage >= maxClientFilteredPages;

  /// Tries the failed page again.
  Future<void> retry() async {
    if (!mounted) return;
    state = state.copyWith(error: null);
    await loadNextPage(force: true);
  }

  static List<Map<String, dynamic>> _rowsOf(Map<String, dynamic> response) {
    final data = response['data'];
    if (data is! List) return const [];
    return [
      for (final row in data)
        if (row is Map) Map<String, dynamic>.from(row),
    ];
  }

  bool _hasMoreOf(Map<String, dynamic> response, int rowCount) {
    final metadata = response['metadata'];
    if (metadata is Map && metadata['hasMore'] is bool) {
      return metadata['hasMore'] as bool;
    }
    return rowCount >= _serverPageSize;
  }
}
