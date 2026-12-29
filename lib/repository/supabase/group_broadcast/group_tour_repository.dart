import 'package:flutter/foundation.dart';
import 'package:chessever/repository/supabase/base_repository.dart';
import 'package:chessever/repository/supabase/fetch_all_pages.dart';
import 'package:chessever/repository/supabase/group_broadcast/group_broadcast.dart';
import 'package:chessever/screens/tour_detail/provider/tour_selection_logic.dart';
import 'package:chessever/utils/event_time_control.dart';
import 'package:chessever/utils/country_utils.dart';
import 'package:country_picker/country_picker.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

final _regexMeta = RegExp(r'[.*+?^${}()|[\]\\]');
final _locationTokenSplitter = RegExp(r'[^\p{L}\p{N}]+', unicode: true);

const Map<String, String> _diacriticFoldMap = {
  'à': 'a', 'á': 'a', 'â': 'a', 'ã': 'a', 'ä': 'a', 'å': 'a', 'ā': 'a',
  'ă': 'a', 'ą': 'a',
  'ç': 'c', 'ć': 'c', 'č': 'c',
  'đ': 'd', 'ď': 'd',
  'è': 'e', 'é': 'e', 'ê': 'e', 'ë': 'e', 'ē': 'e', 'ĕ': 'e', 'ė': 'e',
  'ę': 'e', 'ě': 'e',
  'ğ': 'g',
  'ì': 'i', 'í': 'i', 'î': 'i', 'ï': 'i', 'ĩ': 'i', 'ī': 'i', 'ĭ': 'i',
  'į': 'i', 'ı': 'i', 'İ': 'i',
  'ł': 'l', 'ĺ': 'l', 'ļ': 'l', 'ľ': 'l',
  'ñ': 'n', 'ń': 'n', 'ņ': 'n', 'ň': 'n',
  'ò': 'o', 'ó': 'o', 'ô': 'o', 'õ': 'o', 'ö': 'o', 'ø': 'o', 'ō': 'o',
  'ŏ': 'o', 'ő': 'o',
  'ŕ': 'r', 'ř': 'r',
  'ś': 's', 'ŝ': 's', 'ş': 's', 'š': 's',
  'ţ': 't', 'ť': 't',
  'ù': 'u', 'ú': 'u', 'û': 'u', 'ü': 'u', 'ũ': 'u', 'ū': 'u', 'ŭ': 'u',
  'ů': 'u',
  'ý': 'y', 'ÿ': 'y',
  'ź': 'z', 'ż': 'z', 'ž': 'z',
  'ß': 'ss',
};

const Map<String, String> _accentClasses = {
  'a': '[aàáâãäåāăą]',
  'c': '[cçćč]',
  'd': '[dđď]',
  'e': '[eèéêëēĕėęě]',
  'g': '[gğ]',
  'i': '[iìíîïĩīĭįıİ]',
  'l': '[lłĺļľ]',
  'n': '[nñńņň]',
  'o': '[oòóôõöøōŏő]',
  'r': '[rŕř]',
  's': '[sśŝşš]',
  't': '[tţť]',
  'u': '[uùúûüũūŭů]',
  'y': '[yýÿ]',
  'z': '[zźżž]',
};

String _foldDiacritics(String raw) {
  final buffer = StringBuffer();
  for (final rune in raw.toLowerCase().runes) {
    // Skip combining diacritical marks (U+0300..U+036F)
    if (rune >= 0x0300 && rune <= 0x036F) continue;
    final ch = String.fromCharCode(rune);
    buffer.write(_diacriticFoldMap[ch] ?? ch);
  }
  return buffer.toString();
}

String _escapeRegex(String raw) =>
    raw.replaceAllMapped(_regexMeta, (match) => '\\${match[0]}');

String _toAccentInsensitiveRegex(String raw) {
  final folded = _foldDiacritics(raw.trim());
  final buffer = StringBuffer();
  for (final rune in folded.runes) {
    final ch = String.fromCharCode(rune);
    buffer.write(_accentClasses[ch] ?? _escapeRegex(ch));
  }
  return buffer.toString();
}

List<Country>? _cachedCountries;

List<Country> _allCountries() => _cachedCountries ??= CountryService().getAll();

const Map<String, String> _explicitTwoLetterCountryAliases = {
  'US': 'US',
  'UK': 'GB',
};

const Map<String, String> _extraCountryAliases = {
  'america': 'US',
  'usa': 'US',
  'uk': 'GB',
  'britain': 'GB',
  'great britain': 'GB',
  'holland': 'NL',
  'uae': 'AE',
  'turkiye': 'TR',
  'turkey': 'TR',
  'czechia': 'CZ',
  'korea': 'KR',
  'south korea': 'KR',
  'russia': 'RU',
  'iran': 'IR',
  'viet nam': 'VN',
  'taiwan': 'TW',
  'ivory coast': 'CI',
  'north macedonia': 'MK',
  'macedonia': 'MK',
  'bosnia': 'BA',
};

/// Country name, variation, and 3-letter FIDE terms for [query], or `null`
/// when [query] is not a recognized country name or code.
List<String>? eventLocationCountryTerms(String query) =>
    _resolveCountryLocationTerms(query.trim());

List<String>? _resolveCountryLocationTerms(String trimmed) {
  final folded = _foldDiacritics(trimmed);
  final upper = trimmed.toUpperCase();

  Country? country;
  String? iso2;

  if (trimmed.length == 2) {
    iso2 = _explicitTwoLetterCountryAliases[upper];
  } else {
    final mappedIso2 = CountryUtils.countryNameToIso2(folded);
    if (mappedIso2.length == 2) {
      iso2 = mappedIso2;
    } else {
      iso2 = _extraCountryAliases[folded];
    }
    if (iso2 == null) {
      for (final candidate in _allCountries()) {
        if (_foldDiacritics(candidate.name) == folded) {
          country = candidate;
          iso2 = candidate.countryCode;
          break;
        }
      }
      if (iso2 == null && trimmed.length == 3) {
        final fromFide = CountryUtils.toIso2Code(upper);
        if (fromFide.length == 2) {
          iso2 = fromFide;
        } else {
          final byCode = CountryService().findByCode(upper);
          if (byCode != null) {
            country = byCode;
            iso2 = byCode.countryCode;
          }
        }
      }
    }
  }

  if (iso2 == null) return null;
  country ??= CountryService().findByCode(iso2);
  if (country == null) return null;

  final seen = <String>{};
  final terms = <String>[];
  void addTerm(String term) {
    final clean = term.trim();
    if (clean.isEmpty) return;
    if (seen.add(_foldDiacritics(clean))) {
      terms.add(clean);
    }
  }

  addTerm(country.name);
  for (final variation in CountryUtils.getGamebaseCountryVariations(
    country.name,
  )) {
    addTerm(variation);
  }
  if (trimmed.length >= 3) {
    addTerm(trimmed);
  }
  final fideCode = CountryUtils.toFideCode(iso2);
  if (fideCode.length == 3) {
    addTerm(fideCode);
  }
  return terms;
}

List<String>? _resolvePlaceLocationTokens(String trimmed) {
  if (trimmed.length < 3) return null;
  final rawTokens =
      _foldDiacritics(trimmed)
          .split(_locationTokenSplitter)
          .where((token) => token.isNotEmpty)
          .toList();
  if (rawTokens.isEmpty) return null;
  if (!rawTokens.any((token) => token.length >= 3)) return null;

  final tokens =
      rawTokens.length == 1
          ? rawTokens
          : rawTokens.where((token) => token.length >= 2).take(4).toList();
  return tokens.isEmpty ? null : tokens;
}

/// Accent-tolerant POSIX ERE patterns passed to Postgres `imatch` on
/// `tours.info->>location`.
///
/// Country queries produce a single word-boundary alternation (so `"india"`
/// matches `"India"` and `"IND"` without matching `"Indiana"` or `"Indias"`).
/// Non-country place queries produce up to four word-start patterns (ANDed).
@visibleForTesting
List<String> eventLocationSearchPatterns(String query) {
  final trimmed = query.trim();
  if (trimmed.length < 2) return const [];

  final countryTerms = _resolveCountryLocationTerms(trimmed);
  if (countryTerms != null && countryTerms.isNotEmpty) {
    final body = countryTerms.map(_toAccentInsensitiveRegex).join('|');
    return ['(^|[^[:alnum:]])($body)([^[:alnum:]]|\$)'];
  }

  final tokens = _resolvePlaceLocationTokens(trimmed);
  if (tokens == null) return const [];
  return [
    for (final token in tokens)
      '(^|[^[:alnum:]])${_toAccentInsensitiveRegex(token)}',
  ];
}

/// Dart-side counterpart to [eventLocationSearchPatterns] for ranking events
/// returned with a location string.
bool matchesEventLocation(String? location, String query) {
  final cleanLocation = location?.trim() ?? '';
  final trimmed = query.trim();
  if (cleanLocation.isEmpty || trimmed.length < 2) return false;

  final foldedLocation = _foldDiacritics(cleanLocation);
  final countryTerms = _resolveCountryLocationTerms(trimmed);
  if (countryTerms != null && countryTerms.isNotEmpty) {
    final escaped = countryTerms
        .map((term) => _escapeRegex(_foldDiacritics(term)))
        .join('|');
    final pattern = RegExp(
      r'(?:^|[^\p{L}\p{N}])(?:' + escaped + r')(?:[^\p{L}\p{N}]|$)',
      caseSensitive: false,
      unicode: true,
    );
    return pattern.hasMatch(foldedLocation);
  }

  final tokens = _resolvePlaceLocationTokens(trimmed);
  if (tokens == null) return false;
  for (final token in tokens) {
    final pattern = RegExp(
      r'(?:^|[^\p{L}\p{N}])' + _escapeRegex(token),
      caseSensitive: false,
      unicode: true,
    );
    if (!pattern.hasMatch(foldedLocation)) return false;
  }
  return true;
}

final groupBroadcastRepositoryProvider =
    AutoDisposeProvider<GroupBroadcastRepository>((ref) {
      return GroupBroadcastRepository();
    });

class GroupBroadcastRepository extends BaseRepository {
  /// Fetch group broadcasts matching any provided IDs or names.
  Future<List<GroupBroadcast>> getGroupBroadcastsByIdsOrNames(
    List<String> identifiers,
  ) async {
    if (identifiers.isEmpty) return <GroupBroadcast>[];

    return handleApiCall(() async {
      final values = identifiers
          .map((value) => value.trim())
          .where((value) => value.isNotEmpty)
          .toSet()
          .toList(growable: false);

      if (values.isEmpty) {
        return <GroupBroadcast>[];
      }

      final resultsById = <String, GroupBroadcast>{};

      final byIdResponse = await supabase
          .from('group_broadcasts')
          .select()
          .inFilter('id', values);

      for (final json in byIdResponse as List) {
        final broadcast = GroupBroadcast.fromJson(json);
        resultsById[broadcast.id] = broadcast;
      }

      final byNameResponse = await supabase
          .from('group_broadcasts')
          .select()
          .inFilter('name', values);

      for (final json in byNameResponse as List) {
        final broadcast = GroupBroadcast.fromJson(json);
        resultsById[broadcast.id] = broadcast;
      }

      return resultsById.values.toList(growable: false);
    });
  }

  /// Get tour IDs that belong to current (non-past) events
  /// These are tours whose parent group_broadcast is ongoing or upcoming (not completed)
  /// Returns tour IDs that can be matched against games.tour_id
  Future<Set<String>> getCurrentTourIds() async {
    return handleApiCall(() async {
      // First get current group_broadcast IDs
      // Using dynamic type to prevent Dart from optimizing away null check
      final dynamic currentGroupsResponse = await supabase
          .from('group_broadcasts_current')
          .select('id');

      // Handle null response gracefully
      if (currentGroupsResponse == null) {
        return <String>{};
      }

      final currentGroupIds =
          (currentGroupsResponse as List)
              .map((row) => row['id'] as String)
              .toSet();

      if (currentGroupIds.isEmpty) {
        return <String>{};
      }

      // Then get tour IDs that belong to these group_broadcasts
      // Using dynamic type to prevent Dart from optimizing away null check
      final dynamic toursResponse = await supabase
          .from('tours')
          .select('id, group_broadcast_id')
          .inFilter('group_broadcast_id', currentGroupIds.toList());

      // Handle null response gracefully
      if (toursResponse == null) {
        return <String>{};
      }

      return (toursResponse as List).map((row) => row['id'] as String).toSet();
    });
  }

  /// Get group_broadcast IDs that contain tours with any of the given favorite player FIDE IDs
  Future<Set<String>> getEventIdsWithFavoritePlayers(
    List<int> favoriteFideIds,
  ) async {
    if (favoriteFideIds.isEmpty) return {};

    return handleApiCall(() async {
      // Query tours that have players matching any favorite FIDE ID
      // and return their group_broadcast_id
      final response = await supabase
          .from('tours')
          .select('group_broadcast_id, players')
          .not('group_broadcast_id', 'is', null);

      final matchingIds = <String>{};

      for (final row in response as List) {
        final groupBroadcastId = row['group_broadcast_id'] as String?;
        if (groupBroadcastId == null || groupBroadcastId.isEmpty) continue;

        final players = row['players'] as List?;
        if (players == null || players.isEmpty) continue;

        // Check if any player's fideId matches our favorites
        for (final player in players) {
          if (player is Map) {
            final fideId = player['fideId'];
            if (fideId != null) {
              final fideIdInt =
                  fideId is int ? fideId : int.tryParse(fideId.toString());
              if (fideIdInt != null && favoriteFideIds.contains(fideIdInt)) {
                matchingIds.add(groupBroadcastId);
                break; // Found a match, no need to check other players
              }
            }
          }
        }
      }

      return matchingIds;
    });
  }

  /// Fetch all group broadcasts with optional pagination, sorting, and filters
  Future<List<GroupBroadcast>> getCurrentGroupBroadcasts({
    int? limit,
    int? offset,
    String? afterId,
    String orderBy = 'max_avg_elo',
    bool ascending = false,
    List<String>? timeControlFilters,
    int? minElo,
    int? maxElo,
  }) async {
    return handleApiCall(() async {
      PostgrestFilterBuilder<PostgrestList> filterQuery =
          supabase.from('group_broadcasts_current').select();

      // Apply time control filter (blitz, rapid, standard)
      if (timeControlFilters != null && timeControlFilters.isNotEmpty) {
        filterQuery = filterQuery.inFilter('time_control', timeControlFilters);
      }

      // Apply ELO range filters
      if (minElo != null) {
        filterQuery = filterQuery.gte('max_avg_elo', minElo);
      }
      if (maxElo != null) {
        filterQuery = filterQuery.lte('max_avg_elo', maxElo);
      }
      if (afterId != null) {
        filterQuery = filterQuery.gt('id', afterId);
      }

      PostgrestTransformBuilder<PostgrestList> query = filterQuery;
      query = query.order(orderBy, ascending: ascending);
      if (orderBy != 'id') {
        query = query.order('id', ascending: true);
      }

      if (limit != null) {
        query = query.limit(limit);
      }

      if (offset != null) {
        query = query.range(offset, offset + (limit ?? 100) - 1);
      }

      final dynamic response = await query;
      if (response == null) return <GroupBroadcast>[];
      return (response as List)
          .map((json) => GroupBroadcast.fromJson(json))
          .toList();
    });
  }

  /// Validate current-broadcast cursor advancement in database collation.
  Future<bool> areCurrentGroupBroadcastIdsAfter({
    required String afterId,
    required Set<String> candidateIds,
  }) async {
    if (candidateIds.isEmpty) return true;
    return handleApiCall(() async {
      final response = await supabase
          .from('group_broadcasts_current')
          .select('id')
          .inFilter('id', candidateIds.toList(growable: false))
          .gt('id', afterId);
      final acceptedIds = {
        for (final json in response as List) json['id'] as String,
      };
      return acceptedIds.containsAll(candidateIds);
    });
  }

  Future<List<GroupBroadcast>> getForYouGroupBroadcasts({
    int limit = 20,
    int offset = 0,
    List<String>? timeControlFilters,
    int? minElo,
    int? maxElo,
    List<String>? statusFilters,
  }) async {
    return handleApiCall(() async {
      final response = await supabase.rpc(
        'get_for_you_group_broadcasts',
        params: {
          'p_limit': limit,
          'p_offset': offset,
          'p_time_controls':
              timeControlFilters == null || timeControlFilters.isEmpty
                  ? null
                  : timeControlFilters,
          'p_min_elo': minElo,
          'p_max_elo': maxElo,
          'p_statuses':
              statusFilters == null || statusFilters.isEmpty
                  ? null
                  : statusFilters,
        },
      );

      if (response == null) return <GroupBroadcast>[];
      final rows = (response as List).cast<Map<String, dynamic>>();
      if (rows.isEmpty) return <GroupBroadcast>[];

      // For You pages through its own RPC. Add pin metadata for only this page
      // so the feed's eligibility and offsets still come from that RPC.
      var pins = const <String, dynamic>{};
      try {
        final pinned = await supabase
            .from('group_broadcasts_current')
            .select('id,pinned_at')
            .inFilter('id', rows.map((row) => row['id'] as String).toList())
            .not('pinned_at', 'is', null)
            .timeout(const Duration(seconds: 2));
        pins = {
          for (final row in pinned) row['id'] as String: row['pinned_at'],
        };
      } catch (error) {
        debugPrint('[ForYou] Event pins unavailable: $error');
      }
      return [
        for (final row in rows)
          GroupBroadcast.fromJson({
            ...row,
            if (pins.containsKey(row['id'])) 'pinned_at': pins[row['id']],
          }),
      ];
    });
  }

  /// Server-ranked live events, used as the ordering source for Live first.
  ///
  /// Live first is a query, not a client-side reshuffle: this asks the same
  /// `get_for_you_group_broadcasts` RPC that ranks the normal feed for the
  /// `live` status slice, so the promoted cohort arrives already ordered by
  /// the server's ranking and under the user's own format / Elo filters.
  /// Returning [GroupBroadcast] rather than bare ids means an event the feed
  /// has not paged in yet can be placed without a second round trip.
  Future<List<GroupBroadcast>> getLiveFirstGroupBroadcasts({
    int limit = 60,
    List<String>? timeControlFilters,
    int? minElo,
    int? maxElo,
  }) {
    return getForYouGroupBroadcasts(
      limit: limit,
      offset: 0,
      timeControlFilters: timeControlFilters,
      minElo: minElo,
      maxElo: maxElo,
      statusFilters: const <String>['live'],
    );
  }

  Future<List<GroupBroadcast>> getUpcomingGroupBroadcasts({
    int? limit,
    int? offset,
    String orderBy = 'max_avg_elo',
    bool ascending = false,
  }) async {
    return handleApiCall(() async {
      PostgrestTransformBuilder<PostgrestList> query =
          supabase.from('group_broadcasts_upcoming').select();

      query = query.order(orderBy, ascending: ascending);

      if (limit != null) {
        query = query.limit(limit);
      }

      if (offset != null) {
        query = query.range(offset, offset + (limit ?? 100) - 1);
      }

      final dynamic response = await query;
      if (response == null) return <GroupBroadcast>[];
      return (response as List)
          .map((json) => GroupBroadcast.fromJson(json))
          .toList();
    });
  }

  // group_broadcast_repository.dart
  Future<List<GroupBroadcast>> getPastGroupBroadcasts({
    int? limit,
    int? offset,
    String orderBy = 'date_end',
    bool ascending = false,
  }) async {
    return handleApiCall(() async {
      PostgrestTransformBuilder<PostgrestList> query =
          supabase.from('group_broadcasts_past').select();

      query = query.order(orderBy, ascending: ascending);

      if (limit != null) query = query.limit(limit);
      if (offset != null) query = query.range(offset, offset + limit! - 1);

      final dynamic response = await query;
      if (response == null) return <GroupBroadcast>[];

      return (response as List)
          .map((json) => GroupBroadcast.fromJson(json))
          .toList();
    });
  }

  Future<List<GroupBroadcast>> getCurrentMonthGroupBroadcasts({
    required int selectedYear,
    required int selectedMonth,
    int limit = 50,
    int? offset,
    String orderBy = 'date_end',
    bool ascending = false,
  }) async {
    return handleApiCall(() async {
      final supabaseClient = supabase; // assume this is your instance

      // Calculate first and last day of the selected month
      final startOfMonth = DateTime(selectedYear, selectedMonth, 1);
      final endOfMonth = DateTime(
        selectedYear,
        selectedMonth + 1,
        0,
        23,
        59,
        59,
      );

      // Build query
      PostgrestTransformBuilder<PostgrestList> query = supabaseClient
          .from('group_broadcasts')
          .select()
          .or(
            'and(date_start.gte.${startOfMonth.toIso8601String()},date_start.lte.${endOfMonth.toIso8601String()}),'
            'and(date_end.gte.${startOfMonth.toIso8601String()},date_end.lte.${endOfMonth.toIso8601String()})',
          )
          .order(orderBy, ascending: ascending)
          .limit(limit);

      if (offset != null) {
        query = query.range(offset, offset + limit - 1);
      }

      final dynamic response = await query;
      if (response == null) return <GroupBroadcast>[];

      return (response as List)
          .map((json) => GroupBroadcast.fromJson(json))
          .toList();
    });
  }

  /// Fetch a single group broadcast by its [id]
  Future<GroupBroadcast> getGroupBroadcastById(String id) async {
    return handleApiCall(() async {
      // 1) Direct match on group_broadcasts (existing behaviour)
      final directMatch = await _getGroupBroadcastByIdOrNull(id);
      if (directMatch != null) return directMatch;

      // 2) The incoming ID might actually be a tour_id (common for For You tab)
      final tourRow = await _getTourRowById(id);
      if (tourRow != null) {
        // If the tour knows its group_broadcast_id, prefer the canonical record
        final groupBroadcastId = tourRow['group_broadcast_id'] as String?;
        if (groupBroadcastId != null && groupBroadcastId.isNotEmpty) {
          final fromGroupId = await _getGroupBroadcastByIdOrNull(
            groupBroadcastId,
          );
          if (fromGroupId != null) return fromGroupId;
        }

        // Fall back to a synthesized GroupBroadcast from the tour row
        return _mapTourRowToGroupBroadcast(tourRow);
      }

      // 3) The provided ID might already be the group_broadcast_id stored on tours
      final tourByGroupId = await _getTourRowByGroupId(id);
      if (tourByGroupId != null) {
        return _mapTourRowToGroupBroadcast(
          tourByGroupId,
          overrideGroupBroadcastId: id,
        );
      }

      throw PostgrestException(
        message: 'No rows found',
        code: 'PGRST116',
        details: null,
        hint: null,
      );
    });
  }

  Future<GroupBroadcast> getPastGroupBroadcastById(String id) async {
    return handleApiCall(() async {
      final response =
          await supabase
              .from('group_broadcasts_past')
              .select()
              .eq('id', id)
              .single();

      return GroupBroadcast.fromJson(response);
    });
  }

  /// What a search reads of an event. The inner join leaves out events without
  /// a section: a renamed event can leave an empty row under its old name,
  /// which opened to nothing.
  static const String _searchColumns =
      'id, created_at, name, search, max_avg_elo, date_start, date_end, '
      'time_control, tours!inner(id, location:info->>location)';

  /// Events matching [query] by name/FTS or host location. A failed search
  /// answers with no events unless [throwOnError] is set, for a caller that
  /// tells the two apart.
  Future<List<GroupBroadcast>> searchGroupBroadcastsFromSupabase(
    String query, {
    bool throwOnError = false,
  }) async {
    final trimmedQuery = query.trim();
    if (trimmedQuery.isEmpty) return [];

    try {
      final resultsById = <String, GroupBroadcast>{};

      // Use full-text search with search_fts column (GIN indexed) for performance.
      // Build tsquery: split words and join with & for AND matching.
      final tokens = _extractSearchTokens(trimmedQuery);
      final searchTerms = tokens.isNotEmpty ? tokens : [trimmedQuery];
      final ftsQuery = searchTerms.map((t) => '$t:*').join(' & ');
      final locationPatterns = eventLocationSearchPatterns(trimmedQuery);

      Future<List<GroupBroadcast>> runFts() async {
        final res = await supabase
            .from('group_broadcasts')
            .select(_searchColumns)
            .textSearch('search_fts', ftsQuery)
            .order('date_start', ascending: false, nullsFirst: false)
            .limit(80)
            .limit(1, referencedTable: 'tours');

        final resList = res as List?;
        debugPrint('[Search] FTS query results: ${resList?.length ?? 0}');
        if (resList == null) return const [];
        return [for (final row in resList) GroupBroadcast.fromJson(row)];
      }

      Future<List<GroupBroadcast>> runLocationSearch() async {
        if (locationPatterns.isEmpty) return const [];
        try {
          var locationQuery = supabase
              .from('group_broadcasts')
              .select(_searchColumns);
          for (final pattern in locationPatterns) {
            locationQuery = locationQuery.filter(
              'tours.info->>location',
              'imatch',
              pattern,
            );
          }
          final res = await locationQuery
              .order('date_start', ascending: false, nullsFirst: false)
              .limit(80)
              .limit(1, referencedTable: 'tours');

          final resList = res as List?;
          debugPrint('[Search] Location query results: ${resList?.length ?? 0}');
          if (resList == null) return const [];
          return [for (final row in resList) GroupBroadcast.fromJson(row)];
        } catch (e) {
          debugPrint('[Search] Location query error: $e');
          return const [];
        }
      }

      final parallel = await Future.wait([runFts(), runLocationSearch()]);
      for (final broadcast in parallel[0]) {
        resultsById[broadcast.id] = broadcast;
      }
      for (final broadcast in parallel[1]) {
        final existing = resultsById[broadcast.id];
        if (existing == null ||
            (existing.location == null && broadcast.location != null)) {
          resultsById[broadcast.id] = broadcast;
        }
      }

      // Fallback: if FTS returns few results, also try trigram search on name.
      if (resultsById.length < 10) {
        final trigramRes = await supabase
            .from('group_broadcasts')
            .select(_searchColumns)
            .ilike('name', '%$trimmedQuery%')
            .order('date_start', ascending: false, nullsFirst: false)
            .limit(40)
            .limit(1, referencedTable: 'tours');

        final trigramList = trigramRes as List?;
        if (trigramList != null) {
          for (final row in trigramList) {
            final broadcast = GroupBroadcast.fromJson(row);
            resultsById.putIfAbsent(broadcast.id, () => broadcast);
          }
        }
      }

      // Sort final results by date_start descending (latest events first).
      final results =
          resultsById.values.toList()..sort((a, b) {
            final aDate = a.dateStart;
            final bDate = b.dateStart;
            if (aDate == null && bDate == null) return 0;
            if (aDate == null) return 1;
            if (bDate == null) return -1;
            return bDate.compareTo(aDate); // Descending: latest first
          });

      return results;
    } catch (e) {
      debugPrint('[Search] Error: $e');
      if (throwOnError) rethrow;
      return [];
    }
  }

  /// Every group broadcast in [year], read page by page.
  ///
  /// One capped request ordered by date silently drops the end of the year,
  /// which is every upcoming event, as soon as the year outgrows the cap.
  /// Only the columns [GroupBroadcast.fromJson] reads are selected: the
  /// unused `search_fts` column alone more than doubles each row.
  Future<List<GroupBroadcast>> getGroupBroadcastsForYear({required int year}) {
    return fetchAllPages<GroupBroadcast>(
      (offset, limit) => _getGroupBroadcastsForYearPage(
        year: year,
        offset: offset,
        limit: limit,
      ),
      keyOf: (broadcast) => broadcast.id,
    );
  }

  Future<List<GroupBroadcast>> _getGroupBroadcastsForYearPage({
    required int year,
    required int offset,
    required int limit,
  }) async {
    return handleApiCall(() async {
      final startOfYear = DateTime(year, 1, 1);
      final endOfYear = DateTime(year, 12, 31, 23, 59, 59);

      final startDateStr = startOfYear.toIso8601String();
      final endDateStr = endOfYear.toIso8601String();

      final dynamic response = await supabase
          .from('group_broadcasts')
          .select(
            'id, created_at, name, search, max_avg_elo, date_start, date_end, '
            'time_control, broadcast_writer',
          )
          .or(
            'and(date_start.gte.$startDateStr,date_start.lte.$endDateStr),'
            'and(date_end.gte.$startDateStr,date_end.lte.$endDateStr)',
          )
          .order('date_start', ascending: true)
          .order('id', ascending: true)
          .range(offset, offset + limit - 1);

      if (response == null) return <GroupBroadcast>[];
      return (response as List)
          .map((json) => GroupBroadcast.fromJson(json))
          .toList();
    });
  }

  Future<GroupBroadcast?> _getGroupBroadcastByIdOrNull(String id) async {
    final response =
        await supabase
            .from('group_broadcasts')
            .select()
            .eq('id', id)
            .maybeSingle();

    if (response == null) return null;
    return GroupBroadcast.fromJson(response);
  }

  Future<Map<String, dynamic>?> _getTourRowById(String id) async {
    return supabase.from('tours').select().eq('id', id).maybeSingle();
  }

  Future<Map<String, dynamic>?> _getTourRowByGroupId(String id) async {
    // Use limit(1) instead of maybeSingle() because events with categories
    // (U17, U19, Open, etc.) have multiple tours with the same group_broadcast_id
    final response = await supabase
        .from('tours')
        .select()
        .eq('group_broadcast_id', id)
        .limit(1);
    if (response.isEmpty) return null;
    return response.first;
  }

  static const Set<String> _searchStopWords = {
    'chess',
    'championship',
    'championships',
    'tournament',
    'festival',
    'open',
    'classic',
    'cup',
    'final',
    'finals',
    'men',
    'women',
    'girls',
    'boys',
    'team',
    'teams',
    'event',
  };

  List<String> _extractSearchTokens(String query) {
    final normalized =
        query.toLowerCase().replaceAll(RegExp(r'[^a-z0-9]+'), ' ').trim();
    if (normalized.isEmpty) return const [];
    final tokens =
        normalized
            .split(RegExp(r'\s+'))
            .where((t) => t.isNotEmpty && !_searchStopWords.contains(t))
            .toSet()
            .toList();
    return tokens;
  }

  /// Fetch the (id, slug) of the primary tour under a group_broadcast.
  /// "Primary" = oldest by `created_at`, which mirrors the order Lichess
  /// reports its broadcast tournaments and matches the URL slug Lichess
  /// uses on `lichess.org/broadcast/<slug>/<id>`. Returns null when the
  /// group has no tour rows (e.g. synthesized broadcasts).
  Future<({String id, String slug})?> getPrimaryTourSlugAndId(
    String groupBroadcastId,
  ) async {
    return handleApiCall(() async {
      final dynamic response = await supabase
          .from('tours')
          .select('id, slug')
          .eq('group_broadcast_id', groupBroadcastId)
          .order('created_at', ascending: true)
          .limit(1);

      if (response == null) return null;
      final list = response as List;
      if (list.isEmpty) return null;
      final row = list.first as Map<String, dynamic>;
      final id = row['id'] as String?;
      final slug = row['slug'] as String?;
      if (id == null || id.isEmpty || slug == null || slug.isEmpty) {
        return null;
      }
      return (id: id, slug: slug);
    });
  }

  /// The sections of an event, oldest first, with what
  /// `sectionToOpen` needs to find the one being played.
  Future<List<OpenableSection>> getOpenableSections(String groupBroadcastId) =>
      _readSections(_sections.eq('group_broadcast_id', groupBroadcastId));

  // An event catalog can span groups, or list only part of one group.
  Future<List<OpenableSection>> getEventSections(List<String> ids) =>
      _readSections(_sections.inFilter('id', ids));

  PostgrestFilterBuilder<PostgrestList> get _sections => supabase
      .from('tours')
      .select('id, slug, name, dates, avg_elo, is_mirror, tc:info->>tc');

  Future<List<OpenableSection>> _readSections(
    PostgrestFilterBuilder<PostgrestList> query,
  ) {
    return handleApiCall(() async {
      final response = await query.order('created_at', ascending: true);
      return [
        for (final row in response)
          if (row case {
            'id': final String id,
            'slug': final String slug,
          } when id.isNotEmpty && slug.isNotEmpty)
            (
              id: id,
              slug: slug,
              name: row['name'] as String? ?? '',
              dates: [
                if (row['dates'] case final List dates)
                  for (final date in dates)
                    if (DateTime.tryParse('$date') case final parsed?) parsed,
              ],
              avgElo: (row['avg_elo'] as num?)?.toInt() ?? 0,
              isMirror: row['is_mirror'] == true,
              speed: sectionTimeControl(
                name: row['name'] as String? ?? '',
                clock: row['tc'] as String?,
              ),
            ),
      ];
    });
  }

  /// Get tour IDs that belong to a specific group_broadcast
  /// Used to fetch games for a single event in the For You tab
  Future<List<String>> getTourIdsForGroupBroadcast(
    String groupBroadcastId,
  ) async {
    return handleApiCall(() async {
      final dynamic response = await supabase
          .from('tours')
          .select('id')
          .eq('group_broadcast_id', groupBroadcastId);

      if (response == null) return <String>[];

      return (response as List).map((row) => row['id'] as String).toList();
    });
  }

  /// The tours of each of [groupBroadcastIds], in one read.
  Future<Map<String, List<String>>> getTourIdsByGroupBroadcastIds(
    List<String> groupBroadcastIds,
  ) async {
    if (groupBroadcastIds.isEmpty) return <String, List<String>>{};
    return handleApiCall(() async {
      final dynamic response = await supabase
          .from('tours')
          .select('id, group_broadcast_id')
          .inFilter('group_broadcast_id', groupBroadcastIds);
      if (response == null) return <String, List<String>>{};
      final tourIds = <String, List<String>>{};
      for (final row in response as List) {
        final tourId = row['id'] as String?;
        final groupId = row['group_broadcast_id'] as String?;
        if (tourId == null || groupId == null || groupId.isEmpty) continue;
        tourIds.putIfAbsent(groupId, () => <String>[]).add(tourId);
      }
      return tourIds;
    });
  }

  /// Get mapping from tour_id to group_broadcast_id for given tour IDs
  /// This is used to group games by their parent event (group_broadcast) in For You tab
  Future<Map<String, String>> getTourToGroupBroadcastMapping(
    List<String> tourIds,
  ) async {
    if (tourIds.isEmpty) return {};

    return handleApiCall(() async {
      // Using dynamic type to prevent Dart from optimizing away null check
      final dynamic response = await supabase
          .from('tours')
          .select('id, group_broadcast_id')
          .inFilter('id', tourIds);

      // Handle null response gracefully
      if (response == null) {
        return <String, String>{};
      }

      final mapping = <String, String>{};
      for (final row in response as List) {
        final tourId = row['id'] as String?;
        final groupBroadcastId = row['group_broadcast_id'] as String?;
        if (tourId != null &&
            groupBroadcastId != null &&
            groupBroadcastId.isNotEmpty) {
          mapping[tourId] = groupBroadcastId;
        }
      }
      return mapping;
    });
  }

  /// Get GroupBroadcast details with average ELO for given group_broadcast IDs
  /// Returns a map of group_broadcast_id → GroupBroadcast (with maxAvgElo populated)
  Future<Map<String, GroupBroadcast>> getGroupBroadcastsWithElo(
    List<String> groupBroadcastIds,
  ) async {
    if (groupBroadcastIds.isEmpty) return {};

    return handleApiCall(() async {
      final dynamic response = await supabase
          .from('group_broadcasts')
          .select(
            'id, name, max_avg_elo, date_start, date_end, time_control, created_at, search',
          )
          .inFilter('id', groupBroadcastIds);

      if (response == null) return <String, GroupBroadcast>{};
      final result = <String, GroupBroadcast>{};
      for (final row in response as List) {
        final broadcast = GroupBroadcast.fromJson(row);
        result[broadcast.id] = broadcast;
      }
      return result;
    });
  }

  /// Get group broadcasts by country location.
  /// Queries tours table for location match, then fetches corresponding group_broadcasts.
  /// Returns results sorted with current+upcoming events first, then past events by date.
  ///
  /// [countryName] - The country name (e.g., "Turkey")
  /// [countryCode] - Optional ISO 2-letter code (e.g., "TR") for better matching
  Future<List<GroupBroadcast>> getGroupBroadcastsByCountry({
    required String countryName,
    String? countryCode,
    String? searchQuery,
    int limit = 30,
    int offset = 0,
  }) async {
    return handleApiCall(() async {
      // Build all country name variations for robust matching
      // Database locations may contain: "TUR", "Turkiye", "Turkey", etc.
      final searchVariations = _buildCountrySearchVariations(
        countryName: countryName,
        countryCode: countryCode,
      );

      // Step 1: Query tours with country location filter to get group_broadcast_ids
      // Build OR filter for all country variations
      // Use end-of-string matching (%, Country) since locations are formatted as "City, Country"
      // This prevents false positives like "Turkistan, Kazakhstan" matching Turkey
      final orConditions = searchVariations
          .map((v) => 'info->>location.ilike.%$v')
          .join(',');

      var tourQuery = supabase
          .from('tours')
          .select(
            'id, group_broadcast_id, name, slug, info, dates, avg_elo, search, created_at',
          )
          .or(orConditions);

      // Add search filter if provided
      if (searchQuery != null && searchQuery.trim().isNotEmpty) {
        tourQuery = tourQuery.ilike('name', '%${searchQuery.trim()}%');
      }

      final tourResponse = await tourQuery;

      if ((tourResponse as List).isEmpty) {
        return <GroupBroadcast>[];
      }

      // Step 2: Collect unique group_broadcast_ids and tour data for fallback
      final groupBroadcastIds = <String>{};
      final tourDataById = <String, Map<String, dynamic>>{};

      for (final tour in tourResponse) {
        final groupId = tour['group_broadcast_id'] as String?;
        final tourId = tour['id'] as String;
        tourDataById[tourId] = tour;

        if (groupId != null && groupId.isNotEmpty) {
          groupBroadcastIds.add(groupId);
        }
      }

      // Step 3: Fetch actual group_broadcasts for those that have group_broadcast_id
      Map<String, GroupBroadcast> groupBroadcastsMap = {};
      if (groupBroadcastIds.isNotEmpty) {
        groupBroadcastsMap = await getGroupBroadcastsWithElo(
          groupBroadcastIds.toList(),
        );
      }

      // Step 4: Build result list - use group_broadcast if available, otherwise create from tour
      final seenIds = <String>{};
      final results = <GroupBroadcast>[];

      for (final tour in tourResponse) {
        final groupId = tour['group_broadcast_id'] as String?;
        final tourId = tour['id'] as String;

        GroupBroadcast? broadcast;

        if (groupId != null &&
            groupId.isNotEmpty &&
            groupBroadcastsMap.containsKey(groupId)) {
          // Use the actual group_broadcast
          if (!seenIds.contains(groupId)) {
            broadcast = groupBroadcastsMap[groupId];
            seenIds.add(groupId);
          }
        } else {
          // Create synthetic GroupBroadcast from tour data
          if (!seenIds.contains(tourId)) {
            broadcast = _mapTourRowToGroupBroadcast(tour);
            seenIds.add(tourId);
          }
        }

        if (broadcast != null) {
          results.add(broadcast);
        }
      }

      // Step 5: Sort with current+upcoming first, then past events
      final now = DateTime.now();
      results.sort((a, b) {
        final aIsCurrent = _isCurrentOrUpcoming(a, now);
        final bIsCurrent = _isCurrentOrUpcoming(b, now);

        // Current/upcoming events come first
        if (aIsCurrent && !bIsCurrent) return -1;
        if (!aIsCurrent && bIsCurrent) return 1;

        // Within same category, sort by start date (most recent first for past, soonest first for upcoming)
        final aDate = a.dateStart ?? a.dateEnd ?? a.createdAt;
        final bDate = b.dateStart ?? b.dateEnd ?? b.createdAt;

        if (aIsCurrent) {
          // For current/upcoming: soonest first
          return aDate.compareTo(bDate);
        } else {
          // For past: most recent first
          return bDate.compareTo(aDate);
        }
      });

      // Step 6: Apply pagination
      final paginatedResults = results.skip(offset).take(limit).toList();

      return paginatedResults;
    });
  }

  /// Check if event is current or upcoming (not past)
  bool _isCurrentOrUpcoming(GroupBroadcast broadcast, DateTime now) {
    final endDate = broadcast.dateEnd;
    final startDate = broadcast.dateStart;

    // If we have end date and it's in the past, it's completed
    if (endDate != null && now.isAfter(endDate)) {
      return false;
    }

    // If we only have start date and it's more than a week in the past, consider it past
    if (endDate == null && startDate != null) {
      final weekAfterStart = startDate.add(const Duration(days: 7));
      if (now.isAfter(weekAfterStart)) {
        return false;
      }
    }

    return true;
  }

  GroupBroadcast _mapTourRowToGroupBroadcast(
    Map<String, dynamic> tourRow, {
    String? overrideGroupBroadcastId,
  }) {
    final dates =
        (tourRow['dates'] as List?)
            ?.whereType<String>()
            .map((d) => DateTime.tryParse(d))
            .whereType<DateTime>()
            .toList() ??
        <DateTime>[];

    final info = tourRow['info'] as Map<String, dynamic>?;
    final timeControl = info?['fideTc'] as String? ?? info?['tc'] as String?;

    final search =
        (tourRow['search'] as List?)
            ?.map((e) => e.toString())
            .where((e) => e.isNotEmpty)
            .toList() ??
        <String>[];

    final fallbackSearch =
        <String?>[
          tourRow['slug'] as String?,
          tourRow['name'] as String?,
          tourRow['id'] as String?,
        ].whereType<String>().where((e) => e.isNotEmpty).toList();

    // Get group_broadcast_id, treating empty string as null
    final groupBroadcastIdFromRow = tourRow['group_broadcast_id'] as String?;
    final effectiveGroupBroadcastId =
        (groupBroadcastIdFromRow?.isNotEmpty == true)
            ? groupBroadcastIdFromRow
            : null;

    return GroupBroadcast(
      id:
          overrideGroupBroadcastId ??
          effectiveGroupBroadcastId ??
          tourRow['id'] as String,
      createdAt:
          tourRow['created_at'] != null
              ? DateTime.tryParse(tourRow['created_at'] as String) ??
                  DateTime.now()
              : DateTime.now(),
      name:
          (tourRow['name'] as String?) ??
          (tourRow['slug'] as String?) ??
          'Tournament',
      search: {...search, ...fallbackSearch}.toList(),
      maxAvgElo: tourRow['avg_elo'] as int?,
      dateStart: dates.isNotEmpty ? dates.first : null,
      dateEnd:
          dates.length > 1
              ? dates.last
              : dates.isNotEmpty
              ? dates.first
              : null,
      timeControl: timeControl,
    );
  }

  /// Build a list of country name variations for robust location matching.
  /// Database locations may contain various formats:
  /// - FIDE code: "TUR", "GER", "USA"
  /// - Official name: "Turkiye", "Germany", "United States"
  /// - Common name: "Turkey", "USA"
  List<String> _buildCountrySearchVariations({
    required String countryName,
    String? countryCode,
  }) {
    final variations = <String>{};

    // Add the original country name
    variations.add(countryName);

    // Add gamebase variations (e.g., Turkey -> Turkiye)
    final gamebaseVariations = CountryUtils.getGamebaseCountryVariations(
      countryName,
    );
    variations.addAll(gamebaseVariations);

    // If we have the ISO2 country code, add FIDE code variation
    if (countryCode != null && countryCode.isNotEmpty) {
      final fideCode = CountryUtils.toFideCode(countryCode);
      if (fideCode.isNotEmpty) {
        variations.add(fideCode);
      }
      // Also add the ISO2 code itself (some locations might use "TR" instead of "TUR")
      variations.add(countryCode.toUpperCase());
    }

    return variations.toList();
  }
}
