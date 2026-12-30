import 'package:chessever/desktop/head_to_head/versus_archive_preview.dart';
import 'package:chessever/desktop/head_to_head/versus_models.dart';
import 'package:chessever/desktop/state/desktop_tabs.dart';
import 'package:chessever/providers/country_dropdown_provider.dart';
import 'package:chessever/repository/gamebase/gamebase_repository.dart';
import 'package:chessever/repository/supabase/game/game_repository.dart';
import 'package:chessever/screens/standings/utils/fide_rating_change.dart';
import 'package:chessever/screens/tour_detail/games_tour/models/games_tour_model.dart';
import 'package:chessever/screens/tour_detail/official_round_results_provider.dart';
import 'package:chessever/utils/country_utils.dart';
import 'package:chessever/widgets/game_filter/game_filter_model.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';

// Ported from the phone's Head to Head (chessever-frontend
// lib/screens/for_you/discovery/versus/versus_provider.dart). What is read,
// merged and scored is the phone's; keep them in step when either changes.

/// The Head to Head tab on show: two players, or two countries.
final versusKindProvider = StateProvider<VersusKind>(
  (ref) => VersusKind.players,
);

/// Side A and side B of each Versus tab, kept for one visit to Head to Head
/// ([versusVisitProvider]): a reader who steps into a game comes back to the
/// same matchup, and one who leaves starts over. Countries starts each visit
/// with the reader's own country (the one Countrymen shows) on the left, so
/// one pick makes a matchup. It is the provider's first value, never written
/// from a widget's lifecycle.
final versusSideProvider = StateProvider.family<VersusSide?, (VersusKind, int)>(
  (ref, key) {
    if (key != (VersusKind.countries, 0)) return null;
    final iso2 = ref.read(countryDropdownProvider).valueOrNull?.countryCode;
    if (iso2 == null || iso2.isEmpty) return null;
    final code = CountryUtils.toFideCode(iso2);
    return CountryUtils.fideCodeToCountryName.containsKey(code)
        ? VersusSide.country(code)
        : null;
  },
);

enum MissingCountrySource { archive, broadcasts }

/// The score covers the full matchup, including country archive pages still to load.
class VersusResult {
  VersusResult.broadcast(
    VersusPair pair,
    List<GamesTourModel> broadcasts, {
    this.relayAliases = const {},
    this.verifiedResultIds = const {},
    this.missingCountrySource,
  }) : games = List.unmodifiable(broadcasts),
       score = VersusScore.of(
         pair,
         broadcasts,
         verifiedResultIds: verifiedResultIds,
       ),
       _archive = null,
       filteredScore = null,
       hasMore = false;

  VersusResult.archive(List<VersusArchiveGame> archive)
    : missingCountrySource = null,
      relayAliases = const {},
      verifiedResultIds = const {},
      games = List.unmodifiable(archive.map((game) => game.card)),
      score = versusScoreOfArchive(archive),
      _archive = archive,
      filteredScore = null,
      hasMore = false;

  VersusResult.country({
    required this.score,
    required this.filteredScore,
    required this.games,
    required this.hasMore,
    this.missingCountrySource,
  }) : _archive = null,
       verifiedResultIds = const {},
       relayAliases = const {};

  final MissingCountrySource? missingCountrySource;
  final VersusScore? filteredScore;
  final Map<String, String> relayAliases;
  final Set<String> verifiedResultIds;
  final bool hasMore;
  final List<GamesTourModel> games;
  final VersusScore score;
  final List<VersusArchiveGame>? _archive;

  ({VersusScore score, List<GamesTourModel> games}) narrowed(
    VersusPair pair,
    VersusNarrowing narrowing,
  ) {
    if (filteredScore case final filtered?) {
      return (score: filtered, games: games);
    }
    if (narrowing.isNone) return (score: score, games: games);
    final archive = _archive;
    if (archive != null) {
      final matches = archive.where(narrowing.archive).toList();
      return (
        score: versusScoreOfArchive(matches),
        games: [for (final match in matches) match.card],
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

const _pageSize = 500;

/// Finished archive games in both colour orders for this exact player pair.
Future<VersusResult> _archiveGames(Ref ref, VersusPair pair) async {
  final repo = ref.read(gamebaseRepositoryProvider);
  Future<String?> resolve(int fideId) async {
    final players = await repo.getPlayers(fideId: '$fideId', pageSize: 100);
    for (final p in players) {
      if (p.fideId.trim() == '$fideId' && _uuid.hasMatch(p.id.trim())) {
        return p.id.trim();
      }
    }
    return null;
  }

  final ids = await Future.wait([
    resolve(pair.a.fideId!),
    resolve(pair.b.fideId!),
  ]);
  final a = ids[0];
  final b = ids[1];
  if (a == null || b == null) return VersusResult.archive(const []);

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
  return VersusResult.archive(games);
}

final _uuid = RegExp(
  r'^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$',
  caseSensitive: false,
);

Future<VersusResult> _broadcastGames(Ref ref, VersusPair pair) async {
  final repo = ref.read(gameRepositoryProvider);
  final players = pair.a.kind == VersusKind.players;
  final games = <GamesTourModel>[];
  final seen = <String>{};
  final aliases = <String, String>{};
  // Historic replays can carry modern flags. The dated archive is the source
  // for these games even when a caller is using the broadcast fallback.
  final historicThrough = DateTime.now().toUtc().year - 30;
  var offset = 0;
  do {
    final page = await repo.getHeadToHeadGamesPage(
      fideIds: players ? [pair.a.fideId!, pair.b.fideId!] : null,
      federations: players ? null : [pair.a.id, pair.b.id],
      limit: _pageSize,
      offset: offset,
    );
    for (final row in page.games) {
      if (!seen.add(row.id)) continue;
      try {
        final game = GamesTourModel.fromGame(row);
        if (!players) {
          // game_day can be the relay's last update, decades after a replay.
          final played = game.dateStart;
          if (played == null || played.year <= historicThrough) continue;
        }
        if (pair.a.holds(game.whitePlayer) && pair.b.holds(game.blackPlayer) ||
            pair.b.holds(game.whitePlayer) && pair.a.holds(game.blackPlayer)) {
          games.add(game);
          final alias = page.lichessIds[row.id];
          if (!players && alias != null) aliases[row.id] = alias;
        }
      } catch (_) {
        // A row with no readable players is no head-to-head game.
      }
    }
    offset += page.rawFetched;
    if (page.rawFetched < _pageSize) break;
  } while (true);
  final candidates = [
    for (final game in games)
      if (game.gameStatus.isFinished &&
          !game.isDoubleForfeit &&
          !game.hasStarted)
        game,
  ];
  final verified = <String>{};
  if (candidates.isNotEmpty) {
    final rounds = await ref
        .read(officialRoundResultsRepositoryProvider)
        .getByRoundIds({for (final game in candidates) game.roundId});
    for (final game in candidates) {
      final official = officialPairingForGame(game, rounds);
      if (tournamentGameRecord(game, official: official) ==
          TournamentGameRecord.resultOnly) {
        verified.add(game.gameId);
      }
    }
  }
  return VersusResult.broadcast(
    pair,
    games,
    relayAliases: aliases,
    verifiedResultIds: verified,
  );
}

final versusCountryBroadcastProvider = FutureProvider.autoDispose
    .family<VersusResult, VersusPair>(_broadcastGames);

final versusResultProvider = AsyncNotifierProvider.autoDispose
    .family<VersusResultNotifier, VersusResult, VersusPair>(
      VersusResultNotifier.new,
    );

class VersusResultNotifier
    extends AutoDisposeFamilyAsyncNotifier<VersusResult, VersusPair> {
  Map<String, dynamic>? _cursor;
  final _archiveCards = <String, GamesTourModel>{};
  final _partialDateOrder = <String, DateTime>{};
  List<GamesTourModel> _broadcastCards = [];
  Map<String, dynamic> _request = {};
  int _generation = 0;
  bool _paging = false;
  MissingCountrySource? _missingCountrySource;

  @override
  Future<VersusResult> build(VersusPair pair) async {
    final generation = ++_generation;
    ref.onDispose(() {
      _generation++;
    });
    _paging = false;
    if (pair.a.kind == VersusKind.countries) {
      final query = ref.watch(versusQueryProvider);
      final filter = ref.watch(versusFilterProvider);
      final repo = ref.read(gamebaseRepositoryProvider);
      final relayFuture = ref.watch(
        versusCountryBroadcastProvider(pair).future,
      );
      final relay = await AsyncValue.guard(() => relayFuture);
      final broadcasts =
          relay.valueOrNull ?? VersusResult.broadcast(pair, const []);
      if (generation != _generation) return broadcasts;
      final request = <String, dynamic>{
        'includeReviewedScores': true,
        'sideA': pair.a.id,
        'sideB': pair.b.id,
        'broadcastIds':
            {
              for (final game in broadcasts.games) game.gameId,
              ...broadcasts.relayAliases.values,
            }.toList(),
        if (query.isNotEmpty) 'query': query,
        if (filter.color != GameColorFilter.all) 'color': filter.color.name,
        if (filter.timeControl != GameTimeControlFilter.all)
          'pool':
              filter.timeControl == GameTimeControlFilter.classical
                  ? 'standard'
                  : filter.timeControl.name,
        if (filter.result != GameResultFilter.all)
          'result': switch (filter.result) {
            GameResultFilter.whiteWins => 'W',
            GameResultFilter.blackWins => 'B',
            _ => 'D',
          },
        if (filter.online != GameOnlineFilter.all)
          'online': filter.online == GameOnlineFilter.online,
        if (filter.minYear != GameFilter.defaultMinYear)
          'minYear': filter.minYear,
        if (filter.maxYear != DateTime.now().year) 'maxYear': filter.maxYear,
        if (!filter.eco.isAll) 'eco': filter.eco.exactEcoCodes,
      };
      final response = await AsyncValue.guard(
        () => repo.getFederationGames(request),
      );
      if (response.hasError && !relay.hasError) {
        // Includes older servers that only understand the original search resources.
        return VersusResult.broadcast(
          pair,
          broadcasts.games,
          verifiedResultIds: broadcasts.verifiedResultIds,
          missingCountrySource: MissingCountrySource.archive,
        );
      }
      final page = response.requireValue;
      if (generation != _generation) return broadcasts;
      final covered =
          (page['coveredBroadcastIds'] as List).cast<String>().toSet();
      // Apply the archive's federation membership boundary to relay-only games too.
      final since = DateTime.tryParse(page['eligibleSince'] as String? ?? '');
      final live = VersusResult.broadcast(pair, [
        for (final game in broadcasts.games)
          if ((since == null || !(_gameDate(game)?.isBefore(since) ?? false)) &&
              !covered.contains(game.gameId) &&
              !covered.contains(broadcasts.relayAliases[game.gameId]))
            game,
      ], verifiedResultIds: broadcasts.verifiedResultIds);
      final shown = live.narrowed(
        pair,
        VersusNarrowing(filter: filter, query: query),
      );
      final overall = addCountryArchiveScore(
        live.score,
        pair.a.id,
        page['overall'] as List,
      );
      final filtered = addCountryArchiveScore(
        shown.score,
        pair.a.id,
        page['tally'] as List,
      );
      _missingCountrySource =
          relay.hasError ? MissingCountrySource.broadcasts : null;
      _cursor = null;
      _request = Map.of(request)..remove('broadcastIds');
      _archiveCards.clear();
      _partialDateOrder.clear();
      _broadcastCards = shown.games;
      return _append(page, overall, filtered);
    }
    final (archive, broadcast) =
        await (
          AsyncValue.guard(() => _archiveGames(ref, pair)),
          AsyncValue.guard(() => _broadcastGames(ref, pair)),
        ).wait;
    final archiveCount = archive.valueOrNull?.games.length ?? 0;
    final broadcastCount = broadcast.valueOrNull?.games.length ?? 0;
    if (archiveCount > broadcastCount) return archive.requireValue;
    // Keep the live boards when coverage is equal.
    if (broadcastCount > 0) return broadcast.requireValue;
    // Only report an empty matchup once both sources answered successfully.
    if (archive.hasError) return archive.requireValue;
    return broadcast.requireValue;
  }

  Future<void> loadMore() async {
    final cursor = _cursor;
    final previous = state.valueOrNull;
    if (_paging || cursor == null || previous == null || !previous.hasMore) {
      return;
    }
    final generation = _generation;
    _paging = true;
    try {
      final page = await ref
          .read(gamebaseRepositoryProvider)
          .getFederationGames({..._request, 'after': cursor});
      if (generation == _generation) {
        state = AsyncData(
          _append(page, previous.score, previous.filteredScore!),
        );
      }
    } finally {
      if (generation == _generation) _paging = false;
    }
  }

  VersusResult _append(
    Map<String, dynamic> page,
    VersusScore overall,
    VersusScore filtered,
  ) {
    final rows = (page['data'] as List).cast<Map<String, dynamic>>();
    final next = page['next'] as Map<String, dynamic>?;
    if (next != null &&
        (rows.isEmpty ||
            next['id'] != rows.last['id'] ||
            next['day'] != (rows.last['sortDay'] ?? rows.last['date']) ||
            next['id'] == _cursor?['id'])) {
      throw const FormatException('Invalid federation archive cursor');
    }
    for (final row in rows) {
      final card = versusArchivePreview(row);
      final reviewed = row['reviewedPgn'] as String?;
      _archiveCards[card.gameId] =
          reviewed == null ? card : hydrateVersusCardPosition(card, reviewed);
      if (row['date'] == null && row['sortDay'] is String) {
        _partialDateOrder[card.gameId] = DateTime.parse(
          row['sortDay'] as String,
        );
      }
    }
    _cursor = next;
    // Both feeds have delivered every card above this (date, ID) boundary.
    final cutoff = next == null ? null : DateTime.parse(next['day'] as String);
    final cards = [
      ..._archiveCards.values,
      for (final game in _broadcastCards)
        if (cutoff == null ||
            _beforeCursor(game, cutoff, next!['id'] as String))
          game,
    ];
    cards.sort((a, b) {
      final date = (_gameDate(b)?.millisecondsSinceEpoch ?? 0).compareTo(
        _gameDate(a)?.millisecondsSinceEpoch ?? 0,
      );
      return date != 0 ? date : b.gameId.compareTo(a.gameId);
    });
    return VersusResult.country(
      score: overall,
      filteredScore: filtered,
      games: List.unmodifiable(cards),
      hasMore: next != null,
      missingCountrySource: _missingCountrySource,
    );
  }

  bool _beforeCursor(GamesTourModel game, DateTime day, String id) {
    final date = _gameDate(game);
    if (date == null) return false;
    return date.isAfter(day) ||
        (date.isAtSameMomentAs(day) && game.gameId.compareTo(id) >= 0);
  }

  DateTime? _gameDate(GamesTourModel g) =>
      g.dateStart ?? g.gameDay ?? g.lastMoveTime ?? _partialDateOrder[g.gameId];
}

/// The Head to Head search's words.
final versusQueryProvider = StateProvider<String>((ref) => '');

/// The Head to Head filter dialog's choices, for both tabs.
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

  /// Empties both sides of [kind], the search and the filters.
  void reset(VersusKind kind) {
    _ref.read(versusSideProvider((kind, 0)).notifier).state = null;
    _ref.read(versusSideProvider((kind, 1)).notifier).state = null;
    _clearNarrowing();
  }

  /// Forgets the players and the countries, so the next visit starts fresh.
  void _end() {
    _ref.invalidate(versusSideProvider);
    _clearNarrowing();
  }

  void _clearNarrowing() {
    _ref.invalidate(versusQueryProvider);
    _ref.invalidate(versusFilterProvider);
  }
}
