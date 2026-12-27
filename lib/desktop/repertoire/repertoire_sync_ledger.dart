// The pure merge rules of Repertoire account sync: the per-account ledger of
// every synced row a device knows, last-writer-wins merging with the server,
// tombstones, display order and first-sync adoption. No I/O here: the caller
// reads and writes Supabase and SharedPreferences, and always passes the
// current time in, so every rule is deterministic and testable.
//
// The binding contract is the Repertoire sync contract shared with the phone
// app (sections 2 to 7). The phone keeps the same rules in its own copy.
import 'dart:convert';

import 'package:chessever/desktop/repertoire/my_repertoire_provider.dart';
import 'package:chessever/desktop/repertoire/repertoire_match.dart';
import 'package:chessever/desktop/repertoire/repertoire_positions_provider.dart';
import 'package:chessever/repository/gamebase/search/gamebase_search_models.dart';
import 'package:chessever/widgets/game_filter/game_filter_model.dart';

/// The clock of a settings group nobody has set yet. Any real change wins
/// over it, on the server and in [RepertoireSyncLedger.mergePull].
final DateTime repertoireSyncEpoch = DateTime.utc(1970);

/// The two kinds of `repertoire_entries` row.
enum RepertoireEntryKind {
  opening('opening'),
  position('position');

  const RepertoireEntryKind(this.wire);

  /// The value of the `kind` column.
  final String wire;

  static RepertoireEntryKind? fromWire(Object? value) {
    for (final kind in values) {
      if (kind.wire == value) return kind;
    }
    return null;
  }
}

/// The identity of a row within one account: its kind and `entry_key`.
typedef RepertoireEntryId = ({RepertoireEntryKind kind, String key});

/// One `repertoire_entries` row as this device knows it, live or tombstoned.
class RepertoireSyncEntry {
  RepertoireSyncEntry({
    required this.kind,
    required this.entryKey,
    required Map<String, Object?> data,
    this.positionKey,
    Iterable<String> matchPositionKeys = const [],
    Iterable<String> matchEcoCodes = const [],
    Iterable<String> matchUnindexedEcoCodes = const [],
    required this.sortOrder,
    required DateTime createdAt,
    required DateTime updatedAt,
    DateTime? deletedAt,
    DateTime? serverUpdatedAt,
    this.dirty = false,
  }) : data = Map.unmodifiable(data),
       matchPositionKeys = List.unmodifiable(matchPositionKeys),
       matchEcoCodes = List.unmodifiable(matchEcoCodes),
       matchUnindexedEcoCodes = List.unmodifiable(matchUnindexedEcoCodes),
       createdAt = createdAt.toUtc(),
       updatedAt = updatedAt.toUtc(),
       deletedAt = deletedAt?.toUtc(),
       serverUpdatedAt = serverUpdatedAt?.toUtc();

  /// A new live row for [opening], dirty, created and changed at [now].
  factory RepertoireSyncEntry.fromOpening(
    RepertoireOpening opening, {
    required DateTime now,
    required double sortOrder,
  }) {
    final match = opening.match;
    return RepertoireSyncEntry(
      kind: RepertoireEntryKind.opening,
      entryKey: opening.id,
      data: opening.toJson(),
      // The end position of a named line that replays; null for an opening
      // matched by its ECO codes.
      positionKey: match.positionKeys.firstOrNull,
      matchPositionKeys: match.positionKeys,
      matchEcoCodes: match.ecoCodes,
      matchUnindexedEcoCodes: match.unindexedEcoCodes,
      sortOrder: sortOrder,
      createdAt: now,
      updatedAt: now,
      dirty: true,
    );
  }

  /// A new live row for [position], dirty, created and changed at [now].
  factory RepertoireSyncEntry.fromPosition(
    RepertoirePosition position, {
    required DateTime now,
    required double sortOrder,
  }) {
    final match = position.match;
    return RepertoireSyncEntry(
      kind: RepertoireEntryKind.position,
      entryKey: position.id,
      data: position.toJson(),
      positionKey: position.id,
      matchPositionKeys: match.positionKeys,
      matchEcoCodes: match.ecoCodes,
      matchUnindexedEcoCodes: match.unindexedEcoCodes,
      sortOrder: sortOrder,
      createdAt: now,
      updatedAt: now,
      dirty: true,
    );
  }

  final RepertoireEntryKind kind;
  final String entryKey;

  /// The entry exactly as its `toJson()` wrote it. Kept as received, unknown
  /// keys included.
  final Map<String, Object?> data;
  final String? positionKey;
  final List<String> matchPositionKeys;
  final List<String> matchEcoCodes;
  final List<String> matchUnindexedEcoCodes;
  final double sortOrder;
  final DateTime createdAt;

  /// The client time of the last change: the last-writer-wins clock.
  final DateTime updatedAt;

  /// Non-null when the entry was removed (a tombstone).
  final DateTime? deletedAt;

  /// Set by the server on every applied write; never sent.
  final DateTime? serverUpdatedAt;

  /// A local change the server has not accepted yet.
  final bool dirty;

  RepertoireEntryId get id => (kind: kind, key: entryKey);

  bool get isLive => deletedAt == null;

  /// What this entry matches by, as [RepertoireMatch] reads it.
  RepertoireMatch get match => RepertoireMatch(
    positionKeys: matchPositionKeys,
    ecoCodes: matchEcoCodes,
    fallbackEcoCodes: matchUnindexedEcoCodes,
  );

  /// The opening in [data], or null when this is not an opening row or its
  /// data does not parse.
  RepertoireOpening? get opening =>
      kind == RepertoireEntryKind.opening
          ? RepertoireOpening.fromJson(data)
          : null;

  /// The position in [data], or null when this is not a position row or its
  /// data does not parse.
  RepertoirePosition? get position =>
      kind == RepertoireEntryKind.position
          ? RepertoirePosition.fromJson(data)
          : null;

  RepertoireSyncEntry copyWith({
    Map<String, Object?>? data,
    String? positionKey,
    bool clearPositionKey = false,
    Iterable<String>? matchPositionKeys,
    Iterable<String>? matchEcoCodes,
    Iterable<String>? matchUnindexedEcoCodes,
    double? sortOrder,
    DateTime? createdAt,
    DateTime? updatedAt,
    DateTime? deletedAt,
    bool clearDeletedAt = false,
    bool? dirty,
  }) => RepertoireSyncEntry(
    kind: kind,
    entryKey: entryKey,
    data: data ?? this.data,
    positionKey: clearPositionKey ? null : positionKey ?? this.positionKey,
    matchPositionKeys: matchPositionKeys ?? this.matchPositionKeys,
    matchEcoCodes: matchEcoCodes ?? this.matchEcoCodes,
    matchUnindexedEcoCodes:
        matchUnindexedEcoCodes ?? this.matchUnindexedEcoCodes,
    sortOrder: sortOrder ?? this.sortOrder,
    createdAt: createdAt ?? this.createdAt,
    updatedAt: updatedAt ?? this.updatedAt,
    deletedAt: clearDeletedAt ? null : deletedAt ?? this.deletedAt,
    serverUpdatedAt: serverUpdatedAt,
    dirty: dirty ?? this.dirty,
  );

  /// The row for a PostgREST upsert (`onConflict: user_id,kind,entry_key`):
  /// every column but `server_updated_at`, which the server sets.
  Map<String, Object?> toRow(String userId) => {
    'user_id': userId,
    'kind': kind.wire,
    'entry_key': entryKey,
    'data': data,
    'position_key': positionKey,
    'match_position_keys': matchPositionKeys,
    'match_eco_codes': matchEcoCodes,
    'match_unindexed_eco_codes': matchUnindexedEcoCodes,
    'sort_order': sortOrder,
    'created_at': _wireTime(createdAt),
    'updated_at': _wireTime(updatedAt),
    'deleted_at': deletedAt == null ? null : _wireTime(deletedAt!),
  };

  /// A server row, clean. Null for a row of an unknown kind or without a
  /// key; odd values elsewhere fall back rather than fail.
  static RepertoireSyncEntry? fromRow(Object? raw) {
    if (raw is! Map) return null;
    final kind = RepertoireEntryKind.fromWire(raw['kind']);
    final key = raw['entry_key'];
    if (kind == null || key is! String || key.isEmpty) return null;
    final updatedAt = _readTime(raw['updated_at']) ?? repertoireSyncEpoch;
    return RepertoireSyncEntry(
      kind: kind,
      entryKey: key,
      data: _readData(raw['data']),
      positionKey: _readString(raw['position_key']),
      matchPositionKeys: _readStrings(raw['match_position_keys']),
      matchEcoCodes: _readStrings(raw['match_eco_codes']),
      matchUnindexedEcoCodes: _readStrings(raw['match_unindexed_eco_codes']),
      sortOrder: _readDouble(raw['sort_order']),
      createdAt: _readTime(raw['created_at']) ?? updatedAt,
      updatedAt: updatedAt,
      deletedAt: _readTime(raw['deleted_at']),
      serverUpdatedAt: _readTime(raw['server_updated_at']),
    );
  }

  /// The ledger's local JSON: the row's columns in camelCase plus `dirty`.
  Map<String, Object?> toJson() => {
    'kind': kind.wire,
    'entryKey': entryKey,
    'data': data,
    'positionKey': positionKey,
    'matchPositionKeys': matchPositionKeys,
    'matchEcoCodes': matchEcoCodes,
    'matchUnindexedEcoCodes': matchUnindexedEcoCodes,
    'sortOrder': sortOrder,
    'createdAt': _wireTime(createdAt),
    'updatedAt': _wireTime(updatedAt),
    'deletedAt': deletedAt == null ? null : _wireTime(deletedAt!),
    'serverUpdatedAt':
        serverUpdatedAt == null ? null : _wireTime(serverUpdatedAt!),
    'dirty': dirty,
  };

  static RepertoireSyncEntry? fromJson(Object? raw) {
    if (raw is! Map) return null;
    final kind = RepertoireEntryKind.fromWire(raw['kind']);
    final key = raw['entryKey'];
    if (kind == null || key is! String || key.isEmpty) return null;
    final updatedAt = _readTime(raw['updatedAt']) ?? repertoireSyncEpoch;
    return RepertoireSyncEntry(
      kind: kind,
      entryKey: key,
      data: _readData(raw['data']),
      positionKey: _readString(raw['positionKey']),
      matchPositionKeys: _readStrings(raw['matchPositionKeys']),
      matchEcoCodes: _readStrings(raw['matchEcoCodes']),
      matchUnindexedEcoCodes: _readStrings(raw['matchUnindexedEcoCodes']),
      sortOrder: _readDouble(raw['sortOrder']),
      createdAt: _readTime(raw['createdAt']) ?? updatedAt,
      updatedAt: updatedAt,
      deletedAt: _readTime(raw['deletedAt']),
      serverUpdatedAt: _readTime(raw['serverUpdatedAt']),
      dirty: raw['dirty'] == true,
    );
  }

  /// Whether [other] carries the same row content (everything the push
  /// sends). `dirty` and `serverUpdatedAt` are not compared.
  bool sameContent(RepertoireSyncEntry other) =>
      kind == other.kind &&
      entryKey == other.entryKey &&
      positionKey == other.positionKey &&
      sortOrder == other.sortOrder &&
      _sameTime(createdAt, other.createdAt) &&
      _sameTime(updatedAt, other.updatedAt) &&
      _sameTime(deletedAt, other.deletedAt) &&
      _sameList(matchPositionKeys, other.matchPositionKeys) &&
      _sameList(matchEcoCodes, other.matchEcoCodes) &&
      _sameList(matchUnindexedEcoCodes, other.matchUnindexedEcoCodes) &&
      jsonEncode(data) == jsonEncode(other.data);

  @override
  String toString() =>
      'RepertoireSyncEntry(${kind.wire} $entryKey, sort $sortOrder, '
      'updated $updatedAt${isLive ? '' : ', deleted'}'
      '${dirty ? ', dirty' : ''})';
}

/// The `repertoire_settings` row: the star and the filters, two independent
/// last-writer-wins groups.
class RepertoireSyncSettings {
  RepertoireSyncSettings({
    this.star = RepertoireStarChoice.off,
    DateTime? starUpdatedAt,
    this.pace = GameTimeControlFilter.all,
    this.minRating = GameFilter.defaultMinRating,
    this.maxRating = GameFilter.absoluteMaxRating,
    Iterable<GameSortCriterion> sorts = const [],
    DateTime? filtersUpdatedAt,
    this.starDirty = false,
    this.filtersDirty = false,
    DateTime? serverUpdatedAt,
  }) : starUpdatedAt = (starUpdatedAt ?? repertoireSyncEpoch).toUtc(),
       filtersUpdatedAt = (filtersUpdatedAt ?? repertoireSyncEpoch).toUtc(),
       sorts = List.unmodifiable(sorts),
       serverUpdatedAt = serverUpdatedAt?.toUtc();

  /// The sort fields the server accepts in `sorts`.
  static const syncedSortFields = {
    GamebaseSortField.date,
    GamebaseSortField.whiteElo,
    GamebaseSortField.blackElo,
    GamebaseSortField.avgElo,
  };

  /// The server keeps at most this many sorts.
  static const maxSorts = 8;

  final RepertoireStarChoice star;
  final DateTime starUpdatedAt;
  final GameTimeControlFilter pace;
  final int minRating;
  final int maxRating;
  final List<GameSortCriterion> sorts;
  final DateTime filtersUpdatedAt;
  final bool starDirty;
  final bool filtersDirty;
  final DateTime? serverUpdatedAt;

  bool get dirty => starDirty || filtersDirty;

  /// The filters as the Repertoire state holds them.
  GameFilter get filters => GameFilter(
    timeControl: pace,
    minRating: minRating,
    maxRating: maxRating,
    sorts: sorts,
  );

  /// Whether [filter] holds the same pace, ratings and sorts.
  bool sameFilters(GameFilter filter) =>
      filter.timeControl == pace &&
      filter.minRating == minRating &&
      filter.maxRating == maxRating &&
      _sameList(filter.sorts, sorts);

  bool _sameFilterGroup(RepertoireSyncSettings other) =>
      other.pace == pace &&
      other.minRating == minRating &&
      other.maxRating == maxRating &&
      _sameList(other.sorts, sorts) &&
      _sameTime(other.filtersUpdatedAt, filtersUpdatedAt);

  bool _sameStarGroup(RepertoireSyncSettings other) =>
      other.star == star && _sameTime(other.starUpdatedAt, starUpdatedAt);

  RepertoireSyncSettings copyWith({
    RepertoireStarChoice? star,
    DateTime? starUpdatedAt,
    GameTimeControlFilter? pace,
    int? minRating,
    int? maxRating,
    Iterable<GameSortCriterion>? sorts,
    DateTime? filtersUpdatedAt,
    bool? starDirty,
    bool? filtersDirty,
    DateTime? serverUpdatedAt,
  }) => RepertoireSyncSettings(
    star: star ?? this.star,
    starUpdatedAt: starUpdatedAt ?? this.starUpdatedAt,
    pace: pace ?? this.pace,
    minRating: minRating ?? this.minRating,
    maxRating: maxRating ?? this.maxRating,
    sorts: sorts ?? this.sorts,
    filtersUpdatedAt: filtersUpdatedAt ?? this.filtersUpdatedAt,
    starDirty: starDirty ?? this.starDirty,
    filtersDirty: filtersDirty ?? this.filtersDirty,
    serverUpdatedAt: serverUpdatedAt ?? this.serverUpdatedAt,
  );

  /// This settings' filter group replaced by [other]'s.
  RepertoireSyncSettings _withFiltersOf(
    RepertoireSyncSettings other, {
    required bool dirty,
  }) => copyWith(
    pace: other.pace,
    minRating: other.minRating,
    maxRating: other.maxRating,
    sorts: other.sorts,
    filtersUpdatedAt: other.filtersUpdatedAt,
    filtersDirty: dirty,
  );

  /// The row for a PostgREST upsert (`onConflict: user_id`). Ratings are
  /// kept in the server's 0..3500 range and sorts it does not accept are
  /// left out, so one odd value cannot fail the whole write.
  Map<String, Object?> toRow(String userId) => {
    'user_id': userId,
    'star': star.name,
    'star_updated_at': _wireTime(starUpdatedAt),
    'pace': pace.name,
    'min_rating': _clampRating(minRating),
    'max_rating': _clampRating(maxRating),
    'sorts':
        [
          for (final sort in sorts.where(
            (sort) => syncedSortFields.contains(sort.field),
          ))
            {'field': sort.field.name, 'direction': sort.direction.name},
        ].take(maxSorts).toList(),
    'filters_updated_at': _wireTime(filtersUpdatedAt),
  };

  /// The server row, clean. Null only when [raw] is not a row at all.
  static RepertoireSyncSettings? fromRow(Object? raw) {
    if (raw is! Map) return null;
    return RepertoireSyncSettings(
      star: _enumByName(RepertoireStarChoice.values, raw['star']),
      starUpdatedAt: _readTime(raw['star_updated_at']),
      pace: _enumByName(GameTimeControlFilter.values, raw['pace']),
      minRating: _readRating(raw['min_rating'], GameFilter.defaultMinRating),
      maxRating: _readRating(raw['max_rating'], GameFilter.absoluteMaxRating),
      sorts: _readSorts(raw['sorts']),
      filtersUpdatedAt: _readTime(raw['filters_updated_at']),
      serverUpdatedAt: _readTime(raw['server_updated_at']),
    );
  }

  Map<String, Object?> toJson() => {
    'star': star.name,
    'starUpdatedAt': _wireTime(starUpdatedAt),
    'pace': pace.name,
    'minRating': minRating,
    'maxRating': maxRating,
    'sorts': [
      for (final sort in sorts)
        {'field': sort.field.name, 'direction': sort.direction.name},
    ],
    'filtersUpdatedAt': _wireTime(filtersUpdatedAt),
    'starDirty': starDirty,
    'filtersDirty': filtersDirty,
    'serverUpdatedAt':
        serverUpdatedAt == null ? null : _wireTime(serverUpdatedAt!),
  };

  static RepertoireSyncSettings? fromJson(Object? raw) {
    if (raw is! Map) return null;
    return RepertoireSyncSettings(
      star: _enumByName(RepertoireStarChoice.values, raw['star']),
      starUpdatedAt: _readTime(raw['starUpdatedAt']),
      pace: _enumByName(GameTimeControlFilter.values, raw['pace']),
      minRating: _readRating(raw['minRating'], GameFilter.defaultMinRating),
      maxRating: _readRating(raw['maxRating'], GameFilter.absoluteMaxRating),
      sorts: _readSorts(raw['sorts']),
      filtersUpdatedAt: _readTime(raw['filtersUpdatedAt']),
      starDirty: raw['starDirty'] == true,
      filtersDirty: raw['filtersDirty'] == true,
      serverUpdatedAt: _readTime(raw['serverUpdatedAt']),
    );
  }

  static int _clampRating(int value) =>
      value.clamp(GameFilter.absoluteMinRating, GameFilter.absoluteMaxRating);
}

/// What the server's `repertoire_sync_alerts` derives for an account from
/// its live rows and settings (contract section 5).
class RepertoireAlertCriteria {
  RepertoireAlertCriteria({
    required Iterable<String> ecoCodes,
    required Iterable<String> positionKeys,
    required Iterable<String> unindexedEcoCodes,
    required this.pace,
    required this.minRating,
    required this.maxRating,
    required this.enabled,
  }) : ecoCodes = _sortedUnique(ecoCodes),
       positionKeys = _sortedUnique(positionKeys),
       unindexedEcoCodes = _sortedUnique(unindexedEcoCodes);

  final List<String> ecoCodes;
  final List<String> positionKeys;
  final List<String> unindexedEcoCodes;
  final GameTimeControlFilter pace;
  final int minRating;
  final int maxRating;

  /// The star is on notify and there is at least one code or key.
  final bool enabled;

  @override
  String toString() =>
      'RepertoireAlertCriteria(enabled: $enabled, eco: $ecoCodes, '
      '${positionKeys.length} positions, unindexed: $unindexedEcoCodes)';
}

/// What a device knows of one account's synced Repertoire: every row, live
/// and tombstoned, with its dirty flag, and the settings row.
///
/// Every operation returns a new ledger; none reads the clock.
class RepertoireSyncLedger {
  RepertoireSyncLedger({
    this.adopted = false,
    Map<RepertoireEntryId, RepertoireSyncEntry> entries = const {},
    this.settings,
  }) : entries = Map.unmodifiable(entries);

  /// Builds a ledger from a list of rows; a later row of the same id wins.
  factory RepertoireSyncLedger.fromEntries(
    Iterable<RepertoireSyncEntry> entries, {
    bool adopted = false,
    RepertoireSyncSettings? settings,
  }) => RepertoireSyncLedger(
    adopted: adopted,
    entries: {for (final entry in entries) entry.id: entry},
    settings: settings,
  );

  static final RepertoireSyncLedger empty = RepertoireSyncLedger();

  /// The local JSON version.
  static const version = 1;

  /// Whether this account's first sync on this device has run.
  final bool adopted;
  final Map<RepertoireEntryId, RepertoireSyncEntry> entries;
  final RepertoireSyncSettings? settings;

  RepertoireSyncEntry? entry(RepertoireEntryKind kind, String key) =>
      entries[(kind: kind, key: key)];

  RepertoireSyncLedger _with({
    bool? adopted,
    Map<RepertoireEntryId, RepertoireSyncEntry>? entries,
    RepertoireSyncSettings? settings,
  }) => RepertoireSyncLedger(
    adopted: adopted ?? this.adopted,
    entries: entries ?? this.entries,
    settings: settings ?? this.settings,
  );

  // ---------------------------------------------------------------------
  // Local JSON (contract section 6)

  String encode() => jsonEncode({
    'v': version,
    'adopted': adopted,
    'entries': [for (final entry in entries.values) entry.toJson()],
    'settings': settings?.toJson(),
  });

  /// Reads [encode]'s output. Anything unreadable is an empty ledger; a
  /// single unreadable row is skipped.
  static RepertoireSyncLedger decode(String? raw) {
    if (raw == null || raw.isEmpty) return empty;
    try {
      final doc = jsonDecode(raw);
      if (doc is! Map || doc['v'] != version) return empty;
      final items = doc['entries'];
      return RepertoireSyncLedger.fromEntries(
        [
          if (items is List)
            for (final item in items)
              if (RepertoireSyncEntry.fromJson(item) case final entry?) entry,
        ],
        adopted: doc['adopted'] == true,
        settings: RepertoireSyncSettings.fromJson(doc['settings']),
      );
    } on FormatException {
      return empty;
    } on TypeError {
      return empty;
    }
  }

  // ---------------------------------------------------------------------
  // Order (contract section 4)

  static int compareOrder(RepertoireSyncEntry a, RepertoireSyncEntry b) {
    final bySort = a.sortOrder.compareTo(b.sortOrder);
    if (bySort != 0) return bySort;
    final byCreated = a.createdAt.compareTo(b.createdAt);
    if (byCreated != 0) return byCreated;
    return a.entryKey.compareTo(b.entryKey);
  }

  /// The live rows of [kind] in display order.
  List<RepertoireSyncEntry> liveEntries(RepertoireEntryKind kind) =>
      List.unmodifiable(
        entries.values
            .where((entry) => entry.kind == kind && entry.isLive)
            .toList()
          ..sort(compareOrder),
      );

  /// The `sort_order` of a new entry of [kind] at the end.
  double nextSortOrder(RepertoireEntryKind kind) {
    final live = entries.values.where(
      (entry) => entry.kind == kind && entry.isLive,
    );
    if (live.isEmpty) return 1;
    return live.map((entry) => entry.sortOrder).reduce(_max) + 1;
  }

  /// The live openings in display order. A row that does not parse is
  /// skipped (and kept in the ledger untouched); two rows that read as one
  /// opening show once.
  List<RepertoireOpening> liveOpenings() {
    final seen = <String>{};
    return List.unmodifiable([
      for (final entry in liveEntries(RepertoireEntryKind.opening))
        if (entry.opening case final opening?)
          if (seen.add(opening.id)) opening,
    ]);
  }

  /// The live positions in display order, read as [liveOpenings] reads
  /// openings.
  List<RepertoirePosition> livePositions() {
    final seen = <String>{};
    return List.unmodifiable([
      for (final entry in liveEntries(RepertoireEntryKind.position))
        if (entry.position case final position?)
          if (seen.add(position.id)) position,
    ]);
  }

  /// The visible Repertoire state the ledger holds: live openings, the star
  /// and the filters. Without settings, the defaults.
  RepertoireState visibleState() {
    final settings = this.settings;
    return RepertoireState(
      openings: liveOpenings(),
      star: settings?.star ?? RepertoireStarChoice.off,
      filters: settings?.filters,
    );
  }

  /// The visible positions list the ledger holds.
  List<RepertoirePosition> visiblePositions() => livePositions();

  // ---------------------------------------------------------------------
  // Local changes (contract section 3.2)

  /// Saves [opening]: appended when new, revived at the end when
  /// tombstoned, unchanged when already live.
  RepertoireSyncLedger addOpening(
    RepertoireOpening opening, {
    required DateTime now,
  }) => addOrRevive(
    RepertoireSyncEntry.fromOpening(opening, now: now, sortOrder: 0),
    now: now,
  );

  /// Saves [position], as [addOpening] saves an opening.
  RepertoireSyncLedger addPosition(
    RepertoirePosition position, {
    required DateTime now,
  }) => addOrRevive(
    RepertoireSyncEntry.fromPosition(position, now: now, sortOrder: 0),
    now: now,
  );

  /// Saves the content of [entry] (its kind, key, data, position key and
  /// match arrays; its order, clocks and flags are ignored):
  /// - a new key is appended, dirty;
  /// - a tombstoned key is revived with the new data at the end, dirty,
  ///   keeping its first `created_at`;
  /// - a live key is left unchanged.
  RepertoireSyncLedger addOrRevive(
    RepertoireSyncEntry entry, {
    required DateTime now,
  }) {
    final current = entries[entry.id];
    if (current != null && current.isLive) return this;
    final next = _revived(
      content: entry,
      existing: current,
      sortOrder: nextSortOrder(entry.kind),
      createdAt: current?.createdAt ?? now,
      now: now,
    );
    return _with(entries: {...entries, next.id: next});
  }

  /// Replaces the live opening [oldKey] with [opening] in the same place.
  ///
  /// The new row's `sort_order` is the midpoint of the old row's live
  /// neighbours (first: the next one − 1; last: the previous one + 1; alone:
  /// the old row's own), and the old row is tombstoned. Same key: only the
  /// data and clock change. When [oldKey] is not live, [opening] is added as
  /// [addOpening] adds it. When [opening] is already live under another key,
  /// only the old row is removed.
  RepertoireSyncLedger replaceOpening(
    String oldKey,
    RepertoireOpening opening, {
    required DateTime now,
  }) {
    const kind = RepertoireEntryKind.opening;
    final old = entry(kind, oldKey);
    if (old == null || !old.isLive) return addOpening(opening, now: now);
    final content = RepertoireSyncEntry.fromOpening(
      opening,
      now: now,
      sortOrder: old.sortOrder,
    );
    if (content.entryKey == oldKey) {
      final next = _revived(
        content: content,
        existing: old,
        sortOrder: old.sortOrder,
        createdAt: old.createdAt,
        now: now,
      );
      return _with(entries: {...entries, next.id: next});
    }
    final tombstone = old.copyWith(deletedAt: now, updatedAt: now, dirty: true);
    final existing = entries[content.id];
    if (existing != null && existing.isLive) {
      return _with(entries: {...entries, tombstone.id: tombstone});
    }
    final live = liveEntries(kind);
    final index = live.indexWhere((item) => item.entryKey == oldKey);
    final previous = index > 0 ? live[index - 1] : null;
    final following = index + 1 < live.length ? live[index + 1] : null;
    final sortOrder = switch ((previous, following)) {
      (final before?, final after?) => (before.sortOrder + after.sortOrder) / 2,
      (null, final after?) => after.sortOrder - 1,
      (final before?, null) => before.sortOrder + 1,
      (null, null) => old.sortOrder,
    };
    final next = _revived(
      content: content,
      existing: existing,
      sortOrder: sortOrder,
      createdAt: existing?.createdAt ?? now,
      now: now,
    );
    return _with(entries: {...entries, tombstone.id: tombstone, next.id: next});
  }

  /// Removes the entry [key] of [kind]: a tombstone that keeps its data.
  /// Nothing happens for a key that is not live.
  RepertoireSyncLedger remove(
    RepertoireEntryKind kind,
    String key, {
    required DateTime now,
  }) {
    final current = entry(kind, key);
    if (current == null || !current.isLive) return this;
    final next = current.copyWith(deletedAt: now, updatedAt: now, dirty: true);
    return _with(entries: {...entries, next.id: next});
  }

  /// Puts [before] back in the place of the row [id] (null: no row), as an
  /// add that never reached the server is taken back. Nothing to push for it.
  RepertoireSyncLedger putBack(
    RepertoireEntryId id,
    RepertoireSyncEntry? before,
  ) => _with(
    entries: {
      for (final entry in entries.entries)
        if (entry.key != id) entry.key: entry.value,
      if (before != null) id: before,
    },
  );

  /// Sets the star choice, with its own clock. No change, no write.
  RepertoireSyncLedger setStar(
    RepertoireStarChoice choice, {
    required DateTime now,
  }) {
    final current = settings;
    if (current != null && current.star == choice) return this;
    return _with(
      settings: (current ?? RepertoireSyncSettings()).copyWith(
        star: choice,
        starUpdatedAt: now,
        starDirty: true,
      ),
    );
  }

  /// Sets pace, rating band and sorts together, with their own clock. No
  /// change, no write.
  RepertoireSyncLedger setFilters(GameFilter filter, {required DateTime now}) {
    final current = settings;
    if (current != null && current.sameFilters(filter)) return this;
    return _with(
      settings: (current ?? RepertoireSyncSettings()).copyWith(
        pace: filter.timeControl,
        minRating: filter.minRating,
        maxRating: filter.maxRating,
        sorts: filter.sorts,
        filtersUpdatedAt: now,
        filtersDirty: true,
      ),
    );
  }

  // ---------------------------------------------------------------------
  // Push and pull (contract section 3.2)

  /// The rows to upsert.
  List<RepertoireSyncEntry> get dirtyEntries =>
      List.unmodifiable(entries.values.where((entry) => entry.dirty));

  /// [dirtyEntries] without what the server has [refused] as it is now. The
  /// tombstone of an opening whose replacement was refused waits with it (one
  /// change, one clock: [replaceOpening]), so no device loses the old line
  /// before it can have the new one.
  List<RepertoireSyncEntry> pushable(
    Map<RepertoireEntryId, RepertoireSyncEntry> refused,
  ) {
    final dirty = dirtyEntries;
    final stuck = [
      for (final row in dirty)
        if (refused[row.id]?.sameContent(row) ?? false) row,
    ];
    if (stuck.isEmpty) return dirty;
    return List.unmodifiable(
      dirty.where(
        (row) =>
            !stuck.contains(row) &&
            (row.isLive ||
                !stuck.any(
                  (other) =>
                      other.isLive &&
                      other.kind == row.kind &&
                      _sameTime(other.updatedAt, row.updatedAt),
                )),
      ),
    );
  }

  /// The settings row to upsert, or null when neither group changed.
  RepertoireSyncSettings? get dirtySettings =>
      settings?.dirty == true ? settings : null;

  bool get hasDirty => dirtySettings != null || dirtyEntries.isNotEmpty;

  /// After a successful push of [sentEntries] and [sentSettings]: clears
  /// `dirty` on each row (and settings group) that has not changed again
  /// since it was sent.
  RepertoireSyncLedger markPushed(
    Iterable<RepertoireSyncEntry> sentEntries, [
    RepertoireSyncSettings? sentSettings,
  ]) {
    final next = {...entries};
    for (final sent in sentEntries) {
      final current = next[sent.id];
      if (current != null && current.dirty && current.sameContent(sent)) {
        next[sent.id] = current.copyWith(dirty: false);
      }
    }
    var settings = this.settings;
    if (settings != null && sentSettings != null) {
      settings = settings.copyWith(
        starDirty: settings.starDirty && !settings._sameStarGroup(sentSettings),
        filtersDirty:
            settings.filtersDirty && !settings._sameFilterGroup(sentSettings),
      );
    }
    return _with(entries: next, settings: settings);
  }

  /// Merges a full read of the account's rows and settings row (null: the
  /// account has none):
  /// - a clean local row takes the remote row as is;
  /// - a dirty local row takes the remote row when its `updated_at` is the
  ///   same or later (ties go to the server), else stays to be pushed;
  /// - a local row the server does not have stays only while dirty.
  /// Settings merge the same way, star and filters each on their own clock.
  RepertoireSyncLedger mergePull(
    Iterable<RepertoireSyncEntry> remote, [
    RepertoireSyncSettings? remoteSettings,
  ]) {
    final remoteById = {for (final row in remote) row.id: row};
    final next = <RepertoireEntryId, RepertoireSyncEntry>{};
    for (final local in entries.values) {
      final row = remoteById[local.id];
      if (row == null) {
        if (local.dirty) next[local.id] = local;
      } else {
        next[local.id] = _wins(local, row) ? local : row.copyWith(dirty: false);
      }
    }
    for (final row in remoteById.values) {
      next.putIfAbsent(row.id, () => row.copyWith(dirty: false));
    }
    return RepertoireSyncLedger(
      adopted: adopted,
      entries: next,
      settings: _mergeSettings(settings, remoteSettings),
    );
  }

  static bool _wins(RepertoireSyncEntry local, RepertoireSyncEntry remote) =>
      local.dirty && local.updatedAt.isAfter(remote.updatedAt);

  static RepertoireSyncSettings? _mergeSettings(
    RepertoireSyncSettings? local,
    RepertoireSyncSettings? remote,
  ) {
    if (remote == null) return local != null && local.dirty ? local : null;
    if (local == null) {
      return remote.copyWith(starDirty: false, filtersDirty: false);
    }
    final keepStar =
        local.starDirty && local.starUpdatedAt.isAfter(remote.starUpdatedAt);
    final keepFilters =
        local.filtersDirty &&
        local.filtersUpdatedAt.isAfter(remote.filtersUpdatedAt);
    var merged = remote.copyWith(starDirty: false, filtersDirty: false);
    if (keepStar) {
      merged = merged.copyWith(
        star: local.star,
        starUpdatedAt: local.starUpdatedAt,
        starDirty: true,
      );
    }
    if (keepFilters) merged = merged._withFiltersOf(local, dirty: true);
    return merged;
  }

  // ---------------------------------------------------------------------
  // Adoption (contract section 7)

  /// The first sync of an account on this device, from a successful read of
  /// its [remote] rows and [remoteSettings] (null: no settings row).
  ///
  /// Starts from the remote rows, clean. Each local entry ([localOpenings],
  /// then [localPositions]; callers put the account's own lists first and
  /// the guest scopes' after) whose key is not live remotely is written live
  /// at [now], appended in local order, dirty. A live remote key keeps its
  /// remote order. Nothing is tombstoned or dropped.
  ///
  /// The star is the stronger of [localState]'s and the remote one
  /// (notify > quiet > off); the filters are the remote ones when a remote
  /// settings row exists, else [localState]'s. A group that differs from
  /// the remote row is dirty at [now].
  static RepertoireSyncLedger adopt({
    required Iterable<RepertoireSyncEntry> remote,
    RepertoireSyncSettings? remoteSettings,
    required List<RepertoireOpening> localOpenings,
    required List<RepertoirePosition> localPositions,
    required RepertoireState localState,
    required DateTime now,
  }) {
    var ledger = RepertoireSyncLedger.fromEntries([
      for (final row in remote) row.copyWith(dirty: false),
    ]);
    for (final opening in localOpenings) {
      ledger = ledger._adoptEntry(
        RepertoireSyncEntry.fromOpening(opening, now: now, sortOrder: 0),
        now,
      );
    }
    for (final position in localPositions) {
      ledger = ledger._adoptEntry(
        RepertoireSyncEntry.fromPosition(position, now: now, sortOrder: 0),
        now,
      );
    }

    final RepertoireSyncSettings settings;
    if (remoteSettings == null) {
      final filters = localState.filters;
      settings = RepertoireSyncSettings(
        star: localState.star,
        starUpdatedAt: now,
        pace: filters.timeControl,
        minRating: filters.minRating,
        maxRating: filters.maxRating,
        sorts: filters.sorts,
        filtersUpdatedAt: now,
        starDirty: true,
        filtersDirty: true,
      );
    } else {
      final star = strongerStar(localState.star, remoteSettings.star);
      final clean = remoteSettings.copyWith(
        starDirty: false,
        filtersDirty: false,
      );
      settings =
          star == remoteSettings.star
              ? clean
              : clean.copyWith(star: star, starUpdatedAt: now, starDirty: true);
    }
    return ledger._with(adopted: true, settings: settings);
  }

  RepertoireSyncLedger _adoptEntry(RepertoireSyncEntry local, DateTime now) {
    final current = entries[local.id];
    if (current != null && current.isLive) return this;
    final next = _revived(
      content: local,
      existing: current,
      sortOrder: nextSortOrder(local.kind),
      createdAt: now,
      now: now,
    );
    return _with(entries: {...entries, next.id: next});
  }

  /// The stronger of two star choices: notify > quiet > off.
  static RepertoireStarChoice strongerStar(
    RepertoireStarChoice a,
    RepertoireStarChoice b,
  ) => _starStrength(a) >= _starStrength(b) ? a : b;

  static int _starStrength(RepertoireStarChoice choice) => switch (choice) {
    RepertoireStarChoice.off => 0,
    RepertoireStarChoice.quiet => 1,
    RepertoireStarChoice.notify => 2,
  };

  // ---------------------------------------------------------------------
  // Alerts (contract section 5)

  /// What the server derives into `repertoire_alerts` from this ledger's
  /// live rows (every live row, parsed or not, as the server sees them) and
  /// settings. Codes and keys are cleaned as the server cleans them.
  RepertoireAlertCriteria alertCriteria() {
    final live = entries.values.where((entry) => entry.isLive).toList();
    final eco = _sortedUnique(
      live.expand((entry) => entry.matchEcoCodes).map(_serverEco).nonNulls,
    );
    final keys = _sortedUnique(
      live.expand((entry) => entry.matchPositionKeys).where(_serverKey),
    );
    final ecoSet = eco.toSet();
    final unindexed = _sortedUnique(
      live
          .expand((entry) => entry.matchUnindexedEcoCodes)
          .map(_serverEco)
          .nonNulls
          .where((code) => !ecoSet.contains(code)),
    );
    final settings = this.settings;
    return RepertoireAlertCriteria(
      ecoCodes: eco,
      positionKeys: keys,
      unindexedEcoCodes: unindexed,
      pace: settings?.pace ?? GameTimeControlFilter.all,
      minRating: settings?.minRating ?? GameFilter.defaultMinRating,
      maxRating: settings?.maxRating ?? GameFilter.absoluteMaxRating,
      enabled:
          settings?.star == RepertoireStarChoice.notify &&
          (eco.isNotEmpty || keys.isNotEmpty),
    );
  }

  // ---------------------------------------------------------------------

  /// [content] written live at [now] over [existing] (null: a new row).
  static RepertoireSyncEntry _revived({
    required RepertoireSyncEntry content,
    required RepertoireSyncEntry? existing,
    required double sortOrder,
    required DateTime createdAt,
    required DateTime now,
  }) => RepertoireSyncEntry(
    kind: content.kind,
    entryKey: content.entryKey,
    data: content.data,
    positionKey: content.positionKey,
    matchPositionKeys: content.matchPositionKeys,
    matchEcoCodes: content.matchEcoCodes,
    matchUnindexedEcoCodes: content.matchUnindexedEcoCodes,
    sortOrder: sortOrder,
    createdAt: createdAt,
    updatedAt: now,
    serverUpdatedAt: existing?.serverUpdatedAt,
    dirty: true,
  );
}

// -------------------------------------------------------------------------
// Helpers

final _ecoPattern = RegExp(r'^[A-Z][0-9]{2}$');

String? _serverEco(String code) {
  final normal = code.trim().toUpperCase();
  return _ecoPattern.hasMatch(normal) ? normal : null;
}

bool _serverKey(String key) =>
    key.length >= 10 && key.length <= 256 && key.contains('/');

double _max(double a, double b) => a > b ? a : b;

String _wireTime(DateTime time) => time.toUtc().toIso8601String();

DateTime? _readTime(Object? value) =>
    value is String ? DateTime.tryParse(value)?.toUtc() : null;

String? _readString(Object? value) =>
    value is String && value.isNotEmpty ? value : null;

List<String> _readStrings(Object? value) =>
    value is List ? value.whereType<String>().toList() : const [];

double _readDouble(Object? value) {
  final number = switch (value) {
    final num number => number.toDouble(),
    final String text => double.tryParse(text),
    _ => null,
  };
  return number == null || !number.isFinite ? 0 : number;
}

int _readRating(Object? value, int fallback) => switch (value) {
  final num number when number.isFinite => number.round().clamp(
    GameFilter.absoluteMinRating,
    GameFilter.absoluteMaxRating,
  ),
  _ => fallback,
};

Map<String, Object?> _readData(Object? value) {
  var data = value;
  if (data is String) {
    try {
      data = jsonDecode(data);
    } on FormatException {
      return const {};
    }
  }
  if (data is! Map) return const {};
  return {
    for (final entry in data.entries)
      if (entry.key is String) entry.key as String: entry.value,
  };
}

List<GameSortCriterion> _readSorts(Object? raw) {
  if (raw is! List) return const [];
  return [
    for (final sort in raw.whereType<Map>())
      for (final field in GamebaseSortField.values)
        if (sort['field'] == field.name)
          GameSortCriterion(
            field: field,
            direction:
                sort['direction'] == 'asc'
                    ? GamebaseSortDirection.asc
                    : GamebaseSortDirection.desc,
          ),
  ];
}

T _enumByName<T extends Enum>(List<T> values, Object? name) =>
    values.where((value) => value.name == name).firstOrNull ?? values.first;

List<String> _sortedUnique(Iterable<String> values) =>
    List.unmodifiable(values.toSet().toList()..sort());

bool _sameTime(DateTime? a, DateTime? b) =>
    a == null ? b == null : b != null && a.isAtSameMomentAs(b);

bool _sameList<T>(List<T> a, List<T> b) {
  if (a.length != b.length) return false;
  for (var i = 0; i < a.length; i++) {
    if (a[i] != b[i]) return false;
  }
  return true;
}
