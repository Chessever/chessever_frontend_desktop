import 'package:flutter/foundation.dart';
import 'package:chessever/repository/gamebase/gamebase_repository.dart';
import 'package:chessever/repository/gamebase/memorial_player.dart';
import 'package:chessever/repository/gamebase/memorial_player_local_search.dart';
import 'package:chessever/screens/group_event/group_event_screen.dart';
import 'package:chessever/screens/group_event/providers/live_group_broadcast_id_provider.dart';
import 'package:chessever/screens/gamebase/models/models.dart';
import 'package:chessever/utils/country_utils.dart';
import 'package:country_picker/country_picker.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:chessever/repository/supabase/chess_player/chess_player_repository.dart';
import 'package:chessever/repository/supabase/game/games.dart';
import 'package:chessever/repository/supabase/group_broadcast/group_broadcast.dart';
import 'package:chessever/repository/supabase/group_broadcast/group_tour_repository.dart';
import 'package:chessever/widgets/search/enhanced_group_broadcast_local_storage.dart';
import 'package:chessever/widgets/search/search_result_model.dart';
import 'package:chessever/screens/group_event/model/tour_event_card_model.dart';
import 'package:chessever/repository/local_storage/group_broadcast/group_broadcast_local_storage.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

const _countryPlayerCacheTtl = Duration(minutes: 10);
final _countryPlayerCache = <String, _CountryPlayerCacheEntry>{};

// Cache recent search results to avoid re-fetching
const _searchCacheTtl = Duration(seconds: 30);
final _searchCache = <String, _SearchCacheEntry>{};

class _SearchCacheEntry {
  final EnhancedSearchResult result;
  final DateTime cachedAt;

  _SearchCacheEntry({required this.result, required this.cachedAt});

  bool get isFresh => DateTime.now().difference(cachedAt) < _searchCacheTtl;
}

/// Words that tell no event from another: "chess" and "FIDE", but not the
/// brand "Chess.com", and "and" however it is written.
final _fillerEventWord = RegExp(r'\bfide\b|\bchess\b(?![.\s]?com\b)|\band\b|&');

/// The edition a title opens with: "41st European Club Cup", "2023 FIDE World
/// Rapid Championship".
final _leadingEdition = RegExp(r'^(?:\d+(?:st|nd|rd|th)|(?:19|20)\d\d)\s+');

final _eventWord = RegExp(r'[\p{L}\p{N}]+', unicode: true);

/// An event that began this recently is the current edition of its series.
const _currentEdition = Duration(days: 548);

String _withoutFillerWords(String lowerName) =>
    lowerName
        .replaceAll(_fillerEventWord, ' ')
        .replaceAll(RegExp(r'\s+'), ' ')
        .trim();

Iterable<String> _eventWords(String lowerName) =>
    _eventWord.allMatches(lowerName).map((match) => match[0]!);

/// Orders [events] for [query], each group newest first:
///
/// 1. named by it (the title starts with it), of the last 18 months or ahead
/// 2. running now, with every typed word in the title
/// 3. named by it, but older
/// 4. titles that contain it
/// 5. the rest
///
/// Readers type "world championship" for the "FIDE World Chess Championship",
/// so filler words do not count, unless the query has no other. Nor does the
/// edition a title opens with, unless the query opens with a number itself.
/// The phone app orders by the same rule.
@visibleForTesting
void sortEventsForSearch(
  List<GroupBroadcast> events,
  String query, {
  required DateTime now,
}) {
  final typed = query.toLowerCase().trim();
  final typedKey = _withoutFillerWords(typed);
  final wanted = typedKey.isEmpty ? typed : typedKey;
  final wantedWords = _eventWords(wanted).toList();
  final typedNumber = wanted.startsWith(RegExp(r'\d'));
  DateTime? dayOf(DateTime? time) {
    final utc = time?.toUtc();
    return utc == null ? null : DateTime.utc(utc.year, utc.month, utc.day);
  }

  final today = dayOf(now)!;
  final currentSince = today.subtract(_currentEdition);

  int groupOf(GroupBroadcast event) {
    final lower = event.name.toLowerCase().trim();
    var name = typedKey.isEmpty ? lower : _withoutFillerWords(lower);
    if (!typedNumber) name = name.replaceFirst(_leadingEdition, '');
    final start = dayOf(event.dateStart);
    final end = dayOf(event.dateEnd);

    final named = name.startsWith(wanted);
    final locationMatched = matchesEventLocation(event.location, query);
    if (named && start != null && !start.isBefore(currentSince)) return 1;
    if (start != null &&
        end != null &&
        !start.isAfter(today) &&
        !end.isBefore(today)) {
      if (locationMatched) return 2;
      final words = _eventWords(name).toList();
      if (wantedWords.every(
        (wanted) => words.any((word) => word.startsWith(wanted)),
      )) {
        return 2;
      }
    }
    if (named) return 3;
    return (name.contains(wanted) || locationMatched) ? 4 : 5;
  }

  final groups = {for (final event in events) event.id: groupOf(event)};
  events.sort((a, b) {
    final byGroup = groups[a.id]!.compareTo(groups[b.id]!);
    if (byGroup != 0) return byGroup;

    final aDate = a.dateStart;
    final bDate = b.dateStart;
    if (aDate != null && bDate != null) {
      final byDate = bDate.compareTo(aDate);
      if (byDate != 0) return byDate;
    } else if (aDate != null) {
      return -1;
    } else if (bDate != null) {
      return 1;
    }
    return (b.maxAvgElo ?? 0).compareTo(a.maxAvgElo ?? 0);
  });
}

final supabaseCombinedSearchProvider = AutoDisposeFutureProvider.family<
  EnhancedSearchResult,
  String
>((ref, query) async {
  if (query.trim().length < 2) return EnhancedSearchResult.empty();

  final trimmedQuery = query.trim();

  // Check cache first
  final cacheKey = trimmedQuery.toLowerCase();
  final cached = _searchCache[cacheKey];
  if (cached != null && cached.isFresh) {
    debugPrint('[Search] Cache hit for "$trimmedQuery"');
    return cached.result;
  }
  final detectedCountryIso2 = _detectCountryIsoCode(trimmedQuery);
  final detectedFideCode =
      detectedCountryIso2 != null
          ? CountryUtils.toFideCode(detectedCountryIso2)
          : null;
  final isCountrySearch =
      detectedCountryIso2 != null && detectedFideCode != null;
  final countryIso2 = detectedCountryIso2;
  final fideCountryCode = detectedFideCode;
  final normalizedCountryKey = fideCountryCode?.toUpperCase();

  // Run all searches in parallel for better performance
  final List<String> liveIds =
      ref.read(liveGroupBroadcastIdsProvider).valueOrNull ??
      await ref.read(liveGroupBroadcastIdsProvider.future);

  // A failed player search still shows the events it came with, but is marked
  // so the reader can retry, and is not cached.
  var playersFailed = false;
  List<SearchResult> onPlayersFailed(Object error) {
    debugPrint('[Search] Player search failed: $error');
    playersFailed = true;
    return const [];
  }

  final parallelResults = await Future.wait([
    // 1. Supabase RPC for events
    ref
        .read(groupBroadcastRepositoryProvider)
        .searchGroupBroadcastsFromSupabase(trimmedQuery)
        .timeout(
          const Duration(seconds: 5),
          onTimeout: () => <GroupBroadcast>[],
        )
        .catchError((_) => <GroupBroadcast>[]),
    // 2. Country players (if applicable)
    isCountrySearch && normalizedCountryKey != null
        ? _fetchTopCountryPlayers(
          fideCode: normalizedCountryKey,
          countryIso2: countryIso2!,
        ).catchError(onPlayersFailed)
        : Future.value(<SearchResult>[]),
    // 3. Players by name
    ref
        .read(chessPlayerRepositoryProvider)
        .searchPlayersByNameWords(query: trimmedQuery, limit: 25)
        .then((found) {
          if (!found.complete) playersFailed = true;
          return _playerSearchResults(found.players);
        })
        .catchError(onPlayersFailed),
    // 4. Bundled reviewed Memorial index. This performs no network or database
    // work and therefore cannot lengthen existing player/event queries.
    searchBundledMemorialPlayers(
      query: trimmedQuery,
      includeWithoutGames: true,
      limit: 25,
    ).catchError((_) => <MemorialPlayerSearchMatch>[]),
    // 5. Local cache searches
    ref
        .read(groupBroadcastLocalStorage(GroupEventCategory.current))
        .searchWithScoring(trimmedQuery, liveIds)
        .catchError((_) => EnhancedSearchResult.empty()),
    ref
        .read(groupBroadcastLocalStorage(GroupEventCategory.past))
        .searchWithScoring(trimmedQuery, liveIds)
        .catchError((_) => EnhancedSearchResult.empty()),
  ]);

  final broadcasts = parallelResults[0] as List<GroupBroadcast>;
  final countryPlayerResults = parallelResults[1] as List<SearchResult>;
  final directPlayerResults = parallelResults[2] as List<SearchResult>;
  final memorialMatches = parallelResults[3] as List<MemorialPlayerSearchMatch>;
  final memorialPlayers = memorialMatches
      .map((match) => match.player)
      .toList(growable: false);
  final localSearchCurrent = parallelResults[4] as EnhancedSearchResult;
  final localSearchPast = parallelResults[5] as EnhancedSearchResult;

  debugPrint(
    '[Search] Query: "$trimmedQuery", results: ${broadcasts.length} events, ${directPlayerResults.length} players',
  );

  sortEventsForSearch(broadcasts, trimmedQuery, now: DateTime.now());

  final tournamentResults = <SearchResult>[];
  final playerResults = <SearchResult>[];
  final allPlayers = <SearchPlayer>[];

  for (final gb in broadcasts) {
    final tourEventModel = GroupEventCardModel.fromGroupBroadcast(gb, liveIds);

    tournamentResults.add(
      SearchResult(
        tournament: tourEventModel,
        score: 100.0,
        matchedText: gb.name,
        type: SearchResultType.tournament,
      ),
    );

    // Note: We no longer create SearchPlayers from broadcast search terms
    // because they lack FIDE IDs. Player search results now come entirely
    // from chess_players table which has comprehensive FIDE data.
  }
  final broadcastById = <String, GroupBroadcast>{
    for (final b in broadcasts) b.id: b,
  };

  /// Returns tournament start date for sorting (null if not found)
  DateTime? playerTournamentDate(SearchResult r) {
    final b = broadcastById[r.tournament.id];
    return b?.dateStart;
  }

  // Normalize name for comparison (handles "Lastname, Firstname" vs "Firstname Lastname")
  String normalizeName(String name) {
    final parts =
        name
            .toLowerCase()
            .replaceAll(',', ' ')
            .replaceAll(RegExp(r'\s+'), ' ')
            .trim()
            .split(' ')
            .where((p) => p.isNotEmpty)
            .toList();
    parts.sort();
    return parts.join(' ');
  }

  // Merge only by a reviewed identity. A normalized name is presentation data,
  // not proof that a current player and a historical player are the same person.
  final memorialByFideId = <String, MemorialPlayer>{
    for (final player in memorialPlayers)
      if ((player.fideId ?? '').isNotEmpty) player.fideId!: player,
  };
  String playerIdentityKey(SearchResult result) {
    final player = result.player;
    if (player?.fideId != null && player!.fideId! > 0) {
      return 'fide:${player.fideId}';
    }
    final memorialIdentity = player?.memorialSourceIdentity?.trim();
    if (memorialIdentity != null && memorialIdentity.isNotEmpty) {
      return 'memorial:${memorialIdentity.toLowerCase()}';
    }
    return 'name:${normalizeName(player?.name ?? result.matchedText)}';
  }

  final consumedMemorialKeys = <String>{};
  for (final result in directPlayerResults) {
    final player = result.player;
    if (player == null) {
      playerResults.add(result);
      continue;
    }
    final memorial =
        player.fideId == null
            ? null
            : memorialByFideId[player.fideId.toString()];
    if (memorial == null) {
      playerResults.add(result);
      continue;
    }
    consumedMemorialKeys.add(memorial.profileKey);
    playerResults.add(
      SearchResult(
        tournament: result.tournament,
        score: result.score,
        matchedText: result.matchedText,
        type: result.type,
        player: player.copyWith(
          gamebasePlayerId:
              player.gamebasePlayerId ?? memorial.gamebasePlayerId,
          memorialSourceIdentity: memorial.sourceIdentity,
          memorialRouteId: memorial.routeId,
        ),
      ),
    );
  }
  for (final match in memorialMatches) {
    final memorial = match.player;
    if (consumedMemorialKeys.contains(memorial.profileKey)) continue;
    playerResults.add(_memorialSearchResult(match));
  }

  // Merge country results by the same identity keys.
  if (countryPlayerResults.isNotEmpty) {
    final byIdentity = <String, SearchResult>{
      for (final r in playerResults) playerIdentityKey(r): r,
    };

    for (final countryResult in countryPlayerResults) {
      final key = playerIdentityKey(countryResult);
      final existing = byIdentity[key];
      if (existing == null) {
        byIdentity[key] = countryResult;
      } else {
        // Prefer player with FIDE ID
        final existingHasFideId =
            existing.player?.fideId != null && existing.player!.fideId! > 0;
        final newHasFideId =
            countryResult.player?.fideId != null &&
            countryResult.player!.fideId! > 0;
        if (newHasFideId && !existingHasFideId) {
          byIdentity[key] = countryResult;
        } else if (existingHasFideId == newHasFideId) {
          // Both have or both lack FIDE ID - prefer higher rating
          final existingElo = existing.player?.rating ?? 0;
          final newElo = countryResult.player?.rating ?? 0;
          if (newElo > existingElo) {
            byIdentity[key] = countryResult;
          }
        }
      }
    }
    playerResults
      ..clear()
      ..addAll(byIdentity.values);
  }

  await _backfillMissingPlayerRatings(
    playerResults,
    ref.read(gamebaseRepositoryProvider),
  );

  // Merge resilient local-search results from ALL categories (current + past)
  // This ensures we find events even if Supabase RPC is slow or returns limited results
  final allLocalSearches = [localSearchCurrent, localSearchPast];
  for (final localSearch in allLocalSearches) {
    if (localSearch.tournamentResults.isNotEmpty) {
      final existingIds = {for (final r in tournamentResults) r.tournament.id};
      for (final t in localSearch.tournamentResults) {
        if (!existingIds.contains(t.tournament.id)) {
          tournamentResults.add(t);
          existingIds.add(t.tournament.id);
        }
      }
    }

    // Skip local search player results - they lack FIDE data
    // Player search now relies entirely on chess_players table
  }

  // Score how well a player name matches the query
  int matchScore(String playerName, String query) {
    String normalize(String s) =>
        s
            .toLowerCase()
            .replaceAll(',', ' ')
            .replaceAll(RegExp(r'\s+'), ' ')
            .trim();

    final nQuery = normalize(query);
    final nName = normalize(playerName);

    // Exact match (normalized) = highest score
    if (nName == nQuery) return 100;

    // Check if name starts with query (e.g., "giri" matches "Giri, Anish")
    if (nName.startsWith(nQuery)) return 90;

    // Check if any word in name starts with query
    final nameWords = nName.split(' ');
    if (nameWords.any((w) => w.startsWith(nQuery))) return 85;

    // All query words match name words exactly
    final queryWords = nQuery.split(' ').where((w) => w.isNotEmpty).toList();
    int exactWordMatches = 0;
    for (final qw in queryWords) {
      if (nameWords.contains(qw)) exactWordMatches++;
    }
    if (exactWordMatches == queryWords.length) return 80;

    // Partial word matches
    return 50;
  }

  // Common names can describe different people, so never dedupe a Memorial
  // source identity against a name-only result.
  final deduped = <String, SearchResult>{};
  for (final r in playerResults) {
    final key = playerIdentityKey(r);
    final existing = deduped[key];
    if (existing == null) {
      deduped[key] = r;
    } else {
      // Prefer the one with FIDE ID
      final existingHasFideId =
          existing.player?.fideId != null && existing.player!.fideId! > 0;
      final newHasFideId = r.player?.fideId != null && r.player!.fideId! > 0;
      if (newHasFideId && !existingHasFideId) {
        deduped[key] = r;
      } else if (existingHasFideId == newHasFideId) {
        // Both have or both lack FIDE ID - prefer higher rating
        final existingRating = existing.player?.rating ?? 0;
        final newRating = r.player?.rating ?? 0;
        if (newRating > existingRating) {
          deduped[key] = r;
        }
      }
    }
  }
  playerResults
    ..clear()
    ..addAll(
      deduped.values.map((result) {
        final player = result.player;
        if (player == null) return result;
        final memorial =
            player.fideId == null
                ? null
                : memorialByFideId[player.fideId.toString()];
        if (memorial == null) return result;
        return SearchResult(
          tournament: result.tournament,
          score: result.score,
          matchedText: result.matchedText,
          type: result.type,
          player: player.copyWith(
            gamebasePlayerId:
                player.gamebasePlayerId ?? memorial.gamebasePlayerId,
            memorialSourceIdentity: memorial.sourceIdentity,
            memorialRouteId: memorial.routeId,
          ),
        );
      }),
    );

  playerResults.sort((a, b) {
    // 0. Country match boost (when searching by country)
    if (isCountrySearch) {
      final aMatch = a.player?.fed?.toUpperCase() == fideCountryCode;
      final bMatch = b.player?.fed?.toUpperCase() == fideCountryCode;
      if (aMatch != bMatch) return bMatch ? -1 : 1;
    }

    // 1. A reviewed Memorial source identity is as trustworthy as a valid
    // FIDE ID; historical profiles are not demoted for lacking a modern ID.
    final aHasReviewedIdentity =
        (a.player?.fideId != null && a.player!.fideId! > 0) ||
        (a.player?.memorialSourceIdentity?.trim().isNotEmpty ?? false);
    final bHasReviewedIdentity =
        (b.player?.fideId != null && b.player!.fideId! > 0) ||
        (b.player?.memorialSourceIdentity?.trim().isNotEmpty ?? false);
    if (aHasReviewedIdentity != bHasReviewedIdentity) {
      return aHasReviewedIdentity ? -1 : 1;
    }

    // 2. Match score (higher = better match)
    final aScore = matchScore(a.matchedText, trimmedQuery);
    final bScore = matchScore(b.matchedText, trimmedQuery);
    if (aScore != bScore) return bScore.compareTo(aScore);

    // 3. ELO (higher first)
    final aElo = a.player?.rating ?? 0;
    final bElo = b.player?.rating ?? 0;
    if (aElo != bElo) return bElo.compareTo(aElo);

    // 4. most recent tournament date first
    final aDate = playerTournamentDate(a);
    final bDate = playerTournamentDate(b);
    if (aDate != null && bDate != null) {
      final dateCompare = bDate.compareTo(aDate); // descending: newer first
      if (dateCompare != 0) return dateCompare;
    } else if (aDate != null) {
      return -1; // a has date, b doesn't -> a comes first
    } else if (bDate != null) {
      return 1; // b has date, a doesn't -> b comes first
    }

    // 5. alphabetical
    return a.matchedText.compareTo(b.matchedText);
  });
  if (playerResults.length > 20) {
    playerResults.removeRange(20, playerResults.length);
  }
  // Append country-based players to allPlayers list for completeness
  for (final result in countryPlayerResults) {
    if (result.player != null) {
      allPlayers.add(result.player!);
    }
  }

  final searchResult = EnhancedSearchResult(
    tournamentResults: tournamentResults,
    playerResults: playerResults,
    allPlayers: allPlayers,
    countryFedCode: fideCountryCode,
    playersFailed: playersFailed,
  );
  if (playersFailed) return searchResult;

  // Cache the result
  _searchCache[cacheKey] = _SearchCacheEntry(
    result: searchResult,
    cachedAt: DateTime.now(),
  );

  return searchResult;
});

Future<void> _backfillMissingPlayerRatings(
  List<SearchResult> playerResults,
  GamebaseRepository gamebaseRepository,
) async {
  final lookups = <String, SearchPlayer>{};

  for (final result in playerResults) {
    final player = result.player;
    if (player == null) continue;
    if ((player.rating ?? 0) > 0) continue;
    if (player.memorialSourceIdentity?.trim().isNotEmpty ?? false) continue;

    final lookupKey =
        (player.fideId != null && player.fideId! > 0)
            ? 'fide:${player.fideId}'
            : 'name:${_normalizePlayerLookupName(player.name)}';
    lookups.putIfAbsent(lookupKey, () => player);
  }

  if (lookups.isEmpty) return;

  final resolvedRatings = <String, int?>{};
  await Future.wait(
    lookups.entries.map((entry) async {
      resolvedRatings[entry.key] = await _fetchGamebaseDisplayRating(
        gamebaseRepository,
        entry.value,
      );
    }),
    eagerError: false,
  );

  for (var i = 0; i < playerResults.length; i++) {
    final result = playerResults[i];
    final player = result.player;
    if (player == null || (player.rating ?? 0) > 0) continue;

    final lookupKey =
        (player.fideId != null && player.fideId! > 0)
            ? 'fide:${player.fideId}'
            : 'name:${_normalizePlayerLookupName(player.name)}';
    final fallbackRating = resolvedRatings[lookupKey];
    if (fallbackRating == null || fallbackRating <= 0) continue;

    playerResults[i] = SearchResult(
      tournament: result.tournament,
      score: result.score,
      matchedText: result.matchedText,
      type: result.type,
      player: player.copyWith(rating: fallbackRating),
    );
  }
}

Future<int?> _fetchGamebaseDisplayRating(
  GamebaseRepository gamebaseRepository,
  SearchPlayer player,
) async {
  try {
    if (player.memorialSourceIdentity?.trim().isNotEmpty ?? false) return null;
    final fideId = player.fideId;
    final candidates =
        (fideId != null && fideId > 0)
            ? await gamebaseRepository.getPlayers(
              fideId: fideId.toString(),
              pageSize: 5,
            )
            : await gamebaseRepository.getPlayers(
              name: player.name,
              pageSize: 10,
            );

    if (candidates.isEmpty) return null;

    final normalizedTarget = _normalizePlayerLookupName(player.name);
    GamebasePlayer? bestMatch;

    if (fideId != null && fideId > 0) {
      for (final candidate in candidates) {
        if (candidate.fideId == fideId.toString()) {
          bestMatch = candidate;
          break;
        }
      }
    }

    for (final candidate in candidates) {
      final normalizedCandidate = _normalizePlayerLookupName(candidate.name);
      if (normalizedCandidate == normalizedTarget) {
        bestMatch ??= candidate;
        break;
      }
      if (bestMatch == null &&
          (normalizedCandidate.contains(normalizedTarget) ||
              normalizedTarget.contains(normalizedCandidate))) {
        bestMatch = candidate;
      }
    }

    bestMatch ??= candidates.first;

    final displayRating =
        bestMatch.ratingClassical ??
        bestMatch.ratingRapid ??
        bestMatch.ratingBlitz ??
        bestMatch.highestRating;
    return (displayRating != null && displayRating > 0) ? displayRating : null;
  } catch (_) {
    return null;
  }
}

String _normalizePlayerLookupName(String name) {
  return name
      .toLowerCase()
      .replaceAll(',', ' ')
      .replaceAll(RegExp(r'\s+'), ' ')
      .trim();
}

/// Detects ISO-2 country code from a user query.
/// Supports ISO2/ISO3/FIDE codes and country names.
String? _detectCountryIsoCode(String query) {
  final trimmed = query.trim();
  if (trimmed.isEmpty) return null;

  final upper = trimmed.toUpperCase();
  final countryService = CountryService();

  // Direct code match (ISO2/ISO3)
  final byCode = countryService.findByCode(upper);
  if (byCode != null) return byCode.countryCode;

  // FIDE code -> ISO2
  final isoFromFide = CountryUtils.toIso2Code(upper);
  if (isoFromFide.length == 2 &&
      countryService.findByCode(isoFromFide) != null) {
    return isoFromFide;
  }

  // Name match
  final byName = countryService.findByName(trimmed);
  if (byName != null) return byName.countryCode;

  // Try words split
  for (final part in trimmed.split(RegExp(r'[ ,]+'))) {
    final byPart = countryService.findByName(part);
    if (byPart != null) return byPart.countryCode;
  }

  return null;
}

/// Fetches top players for a country directly from Supabase chess_players.
Future<List<SearchResult>> _fetchTopCountryPlayers({
  required String fideCode,
  required String countryIso2,
  int limit = 30,
}) async {
  final cached = _countryPlayerCache[fideCode];
  if (cached != null && cached.isFresh) {
    return cached.results;
  }

  final supabase = Supabase.instance.client;
  final rows = await supabase
      .from('chess_players')
      .select('fideid, name, title, rating, country')
      .eq('country', fideCode)
      .or('rating.lt.3300,rating.is.null')
      .order('rating', ascending: false, nullsFirst: false)
      .limit(limit);

  final country = CountryService().findByCode(countryIso2)?.name ?? fideCode;
  final placeholderTournament = GroupEventCardModel(
    id: 'country_$fideCode',
    title: '$country players',
    dates: '',
    maxAvgElo: 0,
    timeUntilStart: '',
    tourEventCategory: TourEventCategory.completed,
    timeControl: 'Standard',
    endDate: null,
    startDate: null,
    location: country,
    searchTerms: const [],
  );

  final results =
      (rows as List)
          .map((row) {
            final fideId = row['fideid'] as int?;
            final name = row['name'] as String?;
            if (name == null || name.isEmpty) return null;
            final player = SearchPlayer(
              id: 'country_${fideId ?? name.hashCode}',
              name: name,
              title: row['title'] as String?,
              rating: (row['rating'] as num?)?.toInt(),
              fideId: fideId,
              fed: row['country'] as String?,
              tournamentId: placeholderTournament.id,
              tournamentName: placeholderTournament.title,
            );
            return SearchResult(
              tournament: placeholderTournament,
              score: 95.0,
              matchedText: name,
              type: SearchResultType.player,
              player: player,
            );
          })
          .whereType<SearchResult>()
          .toList();

  _countryPlayerCache[fideCode] = _CountryPlayerCacheEntry(
    results: results,
    cachedAt: DateTime.now(),
  );
  return results;
}

List<SearchResult> _playerSearchResults(List<ChessPlayer> players) {
  final placeholderTournament = GroupEventCardModel(
    id: 'player_search',
    title: 'Player Search',
    dates: '',
    maxAvgElo: 0,
    timeUntilStart: '',
    tourEventCategory: TourEventCategory.completed,
    timeControl: 'Standard',
    endDate: null,
    startDate: null,
    location: '',
    searchTerms: const [],
  );
  return [
    for (final player in players)
      if (player.name.isNotEmpty)
        SearchResult(
          tournament: placeholderTournament,
          score: 95.0,
          matchedText: player.name,
          type: SearchResultType.player,
          player: SearchPlayer(
            id: 'search_${player.fideid}',
            name: player.name,
            title: player.title,
            rating: player.rating,
            fideId: player.fideid,
            fed: player.country,
            tournamentId: placeholderTournament.id,
            tournamentName: placeholderTournament.title,
          ),
        ),
  ];
}

SearchResult _memorialSearchResult(MemorialPlayerSearchMatch match) {
  final memorial = match.player;
  final placeholderTournament = GroupEventCardModel(
    id: 'memorial_${memorial.routeId}',
    title: 'Chess Memorial',
    dates: '',
    maxAvgElo: 0,
    timeUntilStart: '',
    tourEventCategory: TourEventCategory.completed,
    timeControl: 'Standard',
    endDate: null,
    startDate: null,
    location: '',
    searchTerms: const [],
  );
  final player = SearchPlayer(
    id: memorial.profileKey,
    name: memorial.name,
    title: memorial.title,
    rating: memorial.ratingClassical > 0 ? memorial.ratingClassical : null,
    fideId: int.tryParse(memorial.fideId ?? ''),
    fed: memorial.fed.isEmpty ? null : memorial.fed,
    tournamentId: placeholderTournament.id,
    tournamentName: placeholderTournament.title,
    gamebasePlayerId: memorial.gamebasePlayerId,
    memorialSourceIdentity: memorial.sourceIdentity,
    memorialRouteId: memorial.routeId,
  );
  return SearchResult(
    tournament: placeholderTournament,
    score: match.score.toDouble(),
    matchedText: match.matchedText,
    type: SearchResultType.player,
    player: player,
  );
}

class _CountryPlayerCacheEntry {
  _CountryPlayerCacheEntry({required this.results, required this.cachedAt});

  final List<SearchResult> results;
  final DateTime cachedAt;

  bool get isFresh =>
      DateTime.now().difference(cachedAt) < _countryPlayerCacheTtl;
}
