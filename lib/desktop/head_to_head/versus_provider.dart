import 'package:chessever/repository/gamebase/gamebase_repository.dart';
import 'package:chessever/repository/supabase/game/game_repository.dart';
import 'package:chessever/desktop/head_to_head/featured_matchups.dart';
import 'package:chessever/desktop/head_to_head/versus_models.dart';
import 'package:chessever/repository/supabase/chess_player/chess_player_repository.dart';
import 'package:chessever/desktop/state/desktop_tabs.dart';
import 'package:chessever/screens/standings/utils/fide_rating_change.dart';
import 'package:chessever/screens/tour_detail/games_tour/models/games_tour_model.dart';
import 'package:chessever/screens/tour_detail/official_round_results_provider.dart';
import 'package:chessever/widgets/game_filter/game_filter_model.dart';
import 'package:chessever/utils/repeated_games.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';

// Ported from the phone's Head to Head (chessever-frontend
// lib/screens/for_you/discovery/versus/versus_provider.dart). What is read,
// merged and scored is the phone's; keep them in step when either changes.

/// Side A and side B, by slot (0 and 1), kept for one visit to Head to Head
/// ([versusVisitProvider]): a reader who steps into a game comes back to the
/// same matchup, and one who leaves starts over.
final versusSideProvider = StateProvider.family<VersusSide?, int>(
  (ref, slot) => null,
);

/// Puts a famous matchup on the page: its two players at once, and their
/// ratings when they are read.
Future<void> showFeaturedMatchup(
  ProviderContainer container,
  FeaturedMatchup matchup,
) async {
  final sides = [matchup.pair.a, matchup.pair.b];
  final shown = featuredMatchupOf(
    container.read(versusSideProvider(0)),
    container.read(versusSideProvider(1)),
  );
  if (shown == matchup) return;
  for (final (slot, side) in sides.indexed) {
    container.read(versusSideProvider(slot).notifier).state = side;
  }
  container.read(versusQueryProvider.notifier).state = '';
  container.read(versusFilterProvider.notifier).state = GameFilter();
  try {
    final players = await container
        .read(chessPlayerRepositoryProvider)
        .getPlayersByFideIds([for (final side in sides) side.fideId!]);
    for (final slot in const [0, 1]) {
      final side = container.read(versusSideProvider(slot));
      final player = players[side?.fideId];
      // The reader may have picked somebody else meanwhile.
      if (side == null || player == null || !sides.contains(side)) continue;
      container
          .read(versusSideProvider(slot).notifier)
          .state = VersusSide.player(
        fideId: side.fideId!,
        name: side.name,
        title: side.title,
        rating: player.rating,
        federation: side.federation,
      );
    }
  } catch (_) {
    // The page stands without their ratings.
  }
}

/// Every game of a matchup and the score over them.
class VersusResult {
  VersusResult.broadcast(
    VersusPair pair,
    List<GamesTourModel> broadcasts, {
    this.verifiedResultIds = const {},
    this.incomplete = false,
  }) : games = List.unmodifiable(broadcasts),
       score = VersusScore.of(
         pair,
         broadcasts,
         verifiedResultIds: verifiedResultIds,
       ),
       _archive = null,
       _fresh = const [];

  /// The archive's games and, on top of them, the [broadcasts] it does not
  /// have yet: this week's games, and today's.
  factory VersusResult.archiveWith(
    VersusPair pair,
    List<VersusArchiveGame> archive,
    List<GamesTourModel> broadcasts, {
    Set<String> verifiedResultIds = const {},
    bool incomplete = false,
  }) {
    final fresh = versusGamesNotInArchive(
      pair,
      archive,
      broadcasts,
      verifiedResultIds: verifiedResultIds,
    );
    return VersusResult._players(
      archive,
      fresh,
      VersusScore.of(pair, fresh, verifiedResultIds: verifiedResultIds),
      verifiedResultIds,
      incomplete,
    );
  }

  VersusResult._players(
    List<VersusArchiveGame> archive,
    List<GamesTourModel> fresh,
    VersusScore freshScore,
    this.verifiedResultIds,
    this.incomplete,
  ) : games = List.unmodifiable(
        fresh.isEmpty
            ? archive.map((game) => game.card)
            : _newestFirst([...fresh, ...archive.map((game) => game.card)]),
      ),
      score = versusScoreOfArchive(archive) + freshScore,
      _archive = archive,
      _fresh = fresh;

  VersusResult._raw({
    required this.games,
    required this.score,
    required this.verifiedResultIds,
    required this.incomplete,
    required List<VersusArchiveGame>? archive,
    required List<GamesTourModel> fresh,
  }) : _archive = archive,
       _fresh = fresh;

  /// Broadcast games without moves whose result is confirmed elsewhere.
  final Set<String> verifiedResultIds;

  /// One of the two sources did not answer, so games may be missing.
  final bool incomplete;

  final List<GamesTourModel> games;
  final VersusScore score;
  final List<VersusArchiveGame>? _archive;

  /// The games of [games] that are no archive cards, beside an [_archive].
  final List<GamesTourModel> _fresh;

  /// The Chess960 games, by id: the score keeps them apart, and only the
  /// archive's own row says it of some.
  late final Set<String> chess960 = {
    for (final row in _archive ?? const <VersusArchiveGame>[])
      if (row.format == 'freestyle') row.id,
    for (final game in _archive == null ? games : _fresh)
      if (versusBroadcastFormat(game) == 'freestyle') game.gameId,
  };

  /// This result oriented from side B instead of side A.
  VersusResult flipped() {
    final archive = _archive;
    return VersusResult._raw(
      games: games,
      score: score.flipped(),
      archive:
          archive == null ? null : [for (final row in archive) row.flipped()],
      fresh: _fresh,
      verifiedResultIds: verifiedResultIds,
      incomplete: incomplete,
    );
  }

  /// The games [narrowing]'s search and filter sheet leave, counted once for
  /// every choice the card offers on top of them.
  VersusFacets facets(VersusPair pair, VersusNarrowing narrowing) =>
      VersusFacets.of(
        pair,
        narrowing,
        archive: _archive ?? const [],
        broadcasts: _archive == null ? games : _fresh,
        verifiedResultIds: verifiedResultIds,
      );

  ({VersusScore score, List<GamesTourModel> games}) narrowed(
    VersusPair pair,
    VersusNarrowing narrowing,
  ) {
    if (narrowing.isNone && narrowing.chess960) {
      return (score: score, games: games);
    }
    final archive = _archive;
    if (archive != null) {
      final matches = archive.where(narrowing.archive).toList();
      final fresh =
          _fresh.where((game) => narrowing.broadcast(pair, game)).toList();
      final kept = {
        for (final match in matches) match.id,
        for (final game in fresh) game.gameId,
      };
      return (
        score:
            versusScoreOfArchive(matches) +
            VersusScore.of(pair, fresh, verifiedResultIds: verifiedResultIds),
        games: [
          for (final game in games)
            if (kept.contains(game.gameId)) game,
        ],
      );
    }
    final shown =
        games.where((game) => narrowing.broadcast(pair, game)).toList();
    return (
      score: VersusScore.of(pair, shown, verifiedResultIds: verifiedResultIds),
      games: shown,
    );
  }
}

/// Undated games stay after the dated ones; equal days keep their order.
List<GamesTourModel> _newestFirst(List<GamesTourModel> games) {
  int at(GamesTourModel g) =>
      (g.gameDay ?? g.lastMoveTime ?? g.dateStart)?.millisecondsSinceEpoch ?? 0;
  final indexed =
      games.indexed.toList()..sort((x, y) {
        final byDay = at(y.$2).compareTo(at(x.$2));
        return byDay != 0 ? byDay : x.$1.compareTo(y.$1);
      });
  return [for (final (_, game) in indexed) game];
}

const _pageSize = 500;
const _versusCacheTtl = Duration(minutes: 5);

class _GamebasePlayerIdCache {
  static const _maxEntries = 500;
  final _resolved = <int, String>{};
  final _inFlight = <int, Future<String?>>{};

  Future<String?> resolve(GamebaseRepository repo, int fideId) {
    final hit = _resolved[fideId];
    if (hit != null) {
      // Refresh LRU order.
      _resolved.remove(fideId);
      _resolved[fideId] = hit;
      return Future.value(hit);
    }
    return _inFlight[fideId] ??= () async {
      try {
        final players = await repo.getPlayers(fideId: '$fideId', pageSize: 100);
        for (final p in players) {
          if (p.fideId.trim() == '$fideId' && _uuid.hasMatch(p.id.trim())) {
            final id = p.id.trim();
            if (_resolved.length >= _maxEntries) {
              _resolved.remove(_resolved.keys.first);
            }
            _resolved[fideId] = id;
            return id;
          }
        }
        return null;
      } finally {
        _inFlight.remove(fideId);
      }
    }();
  }
}

final _gamebasePlayerIdCacheProvider = Provider<_GamebasePlayerIdCache>(
  (ref) => _GamebasePlayerIdCache(),
);

class _VersusResultCache {
  static const _maxEntries = 60;
  final _entries = <String, ({VersusResult result, DateTime fetchedAt})>{};
  final _inFlight = <String, Future<VersusResult>>{};

  VersusResult? getFresh(String key, DateTime now) {
    final entry = _entries[key];
    if (entry == null) return null;
    if (now.difference(entry.fetchedAt) >= _versusCacheTtl) {
      _entries.remove(key);
      return null;
    }
    _entries.remove(key);
    _entries[key] = entry;
    return entry.result;
  }

  void put(String key, VersusResult result, DateTime now) {
    _entries.remove(key);
    if (_entries.length >= _maxEntries) {
      _entries.remove(_entries.keys.first);
    }
    _entries[key] = (result: result, fetchedAt: now);
  }

  void invalidate(String key) {
    _entries.remove(key);
  }
}

final _versusResultCacheProvider = Provider<_VersusResultCache>(
  (ref) => _VersusResultCache(),
);

/// Clears the cached entry for [pair] (in either side order) and invalidates
/// the provider for [pair].
void invalidateVersusResult(WidgetRef ref, VersusPair pair) {
  ref.read(_versusResultCacheProvider).invalidate(pair.canonicalKey);
  ref.invalidate(versusResultProvider(pair));
}

/// Finished archive games in both colour orders for this exact player pair.
Future<List<VersusArchiveGame>> _archiveGames(Ref ref, VersusPair pair) async {
  final repo = ref.read(gamebaseRepositoryProvider);
  final idCache = ref.read(_gamebasePlayerIdCacheProvider);

  final ids = await Future.wait([
    idCache.resolve(repo, pair.a.fideId!),
    idCache.resolve(repo, pair.b.fideId!),
  ]);
  final a = ids[0];
  final b = ids[1];
  if (a == null || b == null) return const [];

  final games = <VersusArchiveGame>[];
  final seen = <String>{};
  for (var page = 0; ; page++) {
    final response = await repo.getPlayerGames(
      playerId: a,
      opponentId: b,
      pageNumber: page,
      pageSize: _pageSize,
    );
    final rows = response['data'] as List;
    for (final row in rows.whereType<Map<String, dynamic>>()) {
      final game = VersusArchiveGame.fromRow(row);
      if (game != null && seen.add(game.id)) games.add(game);
    }
    if (rows.isEmpty || response['metadata']?['hasMore'] != true) break;
  }
  return games;
}

final _uuid = RegExp(
  r'^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$',
  caseSensitive: false,
);

Future<VersusResult> _broadcastGames(Ref ref, VersusPair pair) async {
  final repo = ref.read(gameRepositoryProvider);
  // A swap can leave this provider while it loads; [ref] is not read again
  // after the first wait.
  final container = ref.container;
  var games = <GamesTourModel>[];
  final seen = <String>{};
  var offset = 0;
  do {
    final page = await repo.getHeadToHeadGamesPage(
      fideIds: [pair.a.fideId!, pair.b.fideId!],
      limit: _pageSize,
      offset: offset,
    );
    for (final row in page.games) {
      if (!seen.add(row.id)) continue;
      try {
        final game = GamesTourModel.fromGame(row);
        if (pair.a.holds(game.whitePlayer) && pair.b.holds(game.blackPlayer) ||
            pair.b.holds(game.whitePlayer) && pair.a.holds(game.blackPlayer)) {
          games.add(game);
        }
      } catch (_) {
        // A row with no readable players is no head-to-head game.
      }
    }
    offset += page.rawFetched;
    if (page.rawFetched < _pageSize) break;
  } while (true);
  games = withoutRepeatedCards(games); // A copy would count in the score.
  final candidates = [
    for (final game in games)
      if (game.gameStatus.isFinished &&
          !game.isDoubleForfeit &&
          !game.hasStarted)
        game,
  ];
  final verified = <String>{};
  var incomplete = false;
  if (candidates.isNotEmpty) {
    try {
      final rounds = await container
          .read(officialRoundResultsRepositoryProvider)
          .getByRoundIds({for (final game in candidates) game.roundId});
      for (final game in candidates) {
        final official = officialPairingForGame(game, rounds);
        if (tournamentGameRecord(game, official: official) ==
            TournamentGameRecord.resultOnly) {
          verified.add(game.gameId);
        }
      }
    } catch (_) {
      // The games with moves stand without it.
      incomplete = true;
    }
  }
  return VersusResult.broadcast(
    pair,
    games,
    verifiedResultIds: verified,
    incomplete: incomplete,
  );
}

Future<VersusResult> _fetchVersusCanonical(
  Ref ref,
  VersusPair canonical,
) async {
  final (archive, broadcast) =
      await (
        AsyncValue.guard(() => _archiveGames(ref, canonical)),
        AsyncValue.guard(() => _broadcastGames(ref, canonical)),
      ).wait;
  final broadcastCount = broadcast.valueOrNull?.score.total.games ?? 0;
  // The archive is a few days late: this week's games come on top of it.
  if (archive.valueOrNull case final rows? when rows.isNotEmpty) {
    final both = VersusResult.archiveWith(
      canonical,
      rows,
      broadcast.valueOrNull?.games ?? const [],
      verifiedResultIds: broadcast.valueOrNull?.verifiedResultIds ?? const {},
      incomplete: broadcast.valueOrNull?.incomplete ?? true,
    );
    if (both.score.total.games > broadcastCount) return both;
  }
  // Keep the live boards when coverage is equal.
  if (broadcast.valueOrNull case final live? when live.games.isNotEmpty) {
    return VersusResult.broadcast(
      canonical,
      live.games,
      verifiedResultIds: live.verifiedResultIds,
      incomplete: archive.hasError || live.incomplete,
    );
  }
  // Only report an empty matchup once both sources answered successfully.
  if (archive.hasError) {
    Error.throwWithStackTrace(archive.error!, archive.stackTrace!);
  }
  return broadcast.requireValue;
}

/// The games of two players: the archive's with this week's on top, or the
/// broadcasts alone when they hold as many. Fetched canonically by sorted
/// FIDE ids and cached for 5 minutes so (A, B) and (B, A) share one fetch. A
/// result that misses one of its sources is not kept.
final versusResultProvider = FutureProvider.autoDispose
    .family<VersusResult, VersusPair>((ref, pair) async {
      final cache = ref.read(_versusResultCacheProvider);
      final canonical = pair.canonical;
      final reversed = pair.isReversedCanonical;
      final key = pair.canonicalKey;

      final hit = cache.getFresh(key, DateTime.now());
      if (hit != null) return reversed ? hit.flipped() : hit;

      final pending = cache._inFlight[key];
      if (pending != null) {
        final result = await pending;
        return reversed ? result.flipped() : result;
      }

      final request = () async {
        final result = await _fetchVersusCanonical(ref, canonical);
        if (!result.incomplete) cache.put(key, result, DateTime.now());
        return result;
      }();
      cache._inFlight[key] = request;
      try {
        final result = await request;
        return reversed ? result.flipped() : result;
      } finally {
        if (identical(cache._inFlight[key], request)) {
          cache._inFlight.remove(key);
        }
      }
    });

/// The Head to Head search's words.
final versusQueryProvider = StateProvider<String>((ref) => '');

/// The Head to Head filter dialog's choices.
final versusFilterProvider = StateProvider<GameFilter>((ref) => GameFilter());

/// Pages a matchup's game opens in a tab of its own. They are part of the
/// visit while Head to Head is still open behind them.
const _versusDetailKinds = {
  TabKind.board,
  TabKind.playerScoreCard,
  TabKind.playerProfile,
};

/// Whether the reader is on Head to Head, or on a page that leads back to it.
/// An open tab is not enough: Head to Head stays mounted behind Home and the
/// other tabs, and going there is leaving it.
bool _visitingVersus(DesktopTabsState tabs) {
  bool leadsBack(DesktopTab tab) =>
      tab.kind == TabKind.headToHead ||
      tab.backHistory.any((route) => route.kind == TabKind.headToHead);
  final active = tabs.active;
  if (active == null) return false;
  return leadsBack(active) ||
      (_versusDetailKinds.contains(active.kind) && tabs.tabs.any(leadsBack));
}

/// The visit to Head to Head, started by its pane. It outlives the pane,
/// which a game opened in the same tab unmounts, and ends when the reader
/// goes anywhere that does not lead back.
final versusVisitProvider = Provider<VersusVisit>((ref) {
  final visit = VersusVisit._(ref);
  ref.listen(desktopTabsProvider, (_, tabs) {
    if (!_visitingVersus(tabs)) visit._end();
  });
  return visit;
});

class VersusVisit {
  VersusVisit._(this._ref);

  final Ref _ref;

  /// Empties both sides, the search and the filters.
  void reset() => _end();

  void _end() {
    _ref.invalidate(versusSideProvider);
    _ref.invalidate(versusQueryProvider);
    _ref.invalidate(versusFilterProvider);
  }
}
