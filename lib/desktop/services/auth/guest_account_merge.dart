import 'dart:convert';

import 'package:crypto/crypto.dart';
import 'package:flutter/foundation.dart';

import 'package:chessever/repository/library/models/library_folder.dart';

/// Columns that are never copied from a guest row into the destination.
///
/// Identity and ownership are re-derived for the destination, and `share_token` is unique per shared folder so a copy
/// must never claim the guest's public link. `primary_tag` is computed by the
/// database, which refuses every row that names it.
const Set<String> kGuestMergeNeverCopiedColumns = {
  'id',
  'user_id',
  'subscriber_id',
  'updated_at',
  'share_token',
  'primary_tag',
};

typedef GuestMergeRow = Map<String, dynamic>;

List<GuestMergeRow> _rowsFromJson(Object? value) {
  if (value is! List) return const [];
  return [
    for (final row in value)
      if (row is Map)
        {for (final entry in row.entries) entry.key.toString(): entry.value},
  ];
}

GuestMergeRow? _rowFromJson(Object? value) {
  if (value is! Map) return null;
  return {for (final entry in value.entries) entry.key.toString(): entry.value};
}

String _text(Object? value) => value?.toString().trim() ?? '';

/// The data carried across an account switch, for one account.
///
/// Rows are raw Supabase maps so columns the desktop models do not read yet
/// (for example `is_liked_games`) survive the round trip untouched.
/// Purchased entitlements are deliberately absent: subscriptions belong to the
/// identity that paid and are never moved by a data merge.
@immutable
class GuestAccountRows {
  const GuestAccountRows({
    this.favoritePlayers = const [],
    this.favoriteEvents = const [],
    this.folders = const [],
    this.savedAnalyses = const [],
    this.bookSubscriptions = const [],
    this.engineSettings,
    this.notificationPreferences,
  });

  factory GuestAccountRows.fromJson(Map<String, dynamic> json) {
    return GuestAccountRows(
      favoritePlayers: _rowsFromJson(json['favorite_players']),
      favoriteEvents: _rowsFromJson(json['favorite_events']),
      folders: _rowsFromJson(json['folders']),
      savedAnalyses: _rowsFromJson(json['saved_analyses']),
      bookSubscriptions: _rowsFromJson(json['book_subscriptions']),
      engineSettings: _rowFromJson(json['engine_settings']),
      notificationPreferences: _rowFromJson(json['notification_preferences']),
    );
  }

  final List<GuestMergeRow> favoritePlayers;
  final List<GuestMergeRow> favoriteEvents;
  final List<GuestMergeRow> folders;
  final List<GuestMergeRow> savedAnalyses;
  final List<GuestMergeRow> bookSubscriptions;
  final GuestMergeRow? engineSettings;
  final GuestMergeRow? notificationPreferences;

  bool get isEmpty =>
      favoritePlayers.isEmpty &&
      favoriteEvents.isEmpty &&
      folders.isEmpty &&
      savedAnalyses.isEmpty &&
      bookSubscriptions.isEmpty &&
      engineSettings == null &&
      notificationPreferences == null;

  Map<String, dynamic> toJson() => {
    'favorite_players': favoritePlayers,
    'favorite_events': favoriteEvents,
    'folders': folders,
    'saved_analyses': savedAnalyses,
    'book_subscriptions': bookSubscriptions,
    'engine_settings': engineSettings,
    'notification_preferences': notificationPreferences,
  };
}

/// Guest data captured BEFORE the auth switch. After the switch, row level
/// security hides the guest's rows, so this copy is the only way to carry
/// them. The guest's own rows are never deleted by the client.
@immutable
class GuestAccountSnapshot {
  const GuestAccountSnapshot({
    required this.guestUserId,
    required this.capturedAt,
    this.rows = const GuestAccountRows(),
    this.leavesPage = false,
    this.targetUserId,
    this.rest,
  });

  factory GuestAccountSnapshot.fromJson(Map<String, dynamic> json) {
    final rest = json['rest'];
    return GuestAccountSnapshot(
      guestUserId: _text(json['guest_user_id']),
      capturedAt:
          DateTime.tryParse(_text(json['captured_at'])) ??
          DateTime.fromMillisecondsSinceEpoch(0),
      rows: GuestAccountRows.fromJson(
        (json['rows'] as Map?)?.cast<String, dynamic>() ?? const {},
      ),
      leavesPage: json['leaves_page'] == true,
      targetUserId: json['target_user_id'] as String?,
      rest:
          rest is Map
              ? GuestMergePlan.fromTables({
                for (final entry in rest.entries)
                  entry.key.toString(): _rowsFromJson(entry.value),
              })
              : null,
    );
  }

  final String guestUserId;
  final DateTime capturedAt;

  /// All the guest had. Empty once [rest] is planned.
  final GuestAccountRows rows;

  /// The website's sign-in leaves the page, and the next page does not know
  /// which guest started it.
  final bool leavesPage;

  /// The account the guest signed in to. Set once, when that is certain;
  /// without it nobody gets this copy.
  final String? targetUserId;

  /// The rows still to write into [targetUserId]'s account. It only shrinks:
  /// what was written and removed by the person since does not come back.
  final GuestMergePlan? rest;

  GuestAccountSnapshot ownedBy(String userId) => GuestAccountSnapshot(
    guestUserId: guestUserId,
    capturedAt: capturedAt,
    rows: rows,
    targetUserId: userId,
  );

  GuestAccountSnapshot withRest(GuestMergePlan rest) => GuestAccountSnapshot(
    guestUserId: guestUserId,
    capturedAt: capturedAt,
    targetUserId: targetUserId,
    rest: rest,
  );

  Map<String, dynamic> toJson() => {
    'guest_user_id': guestUserId,
    'captured_at': capturedAt.toUtc().toIso8601String(),
    'leaves_page': leavesPage,
    'target_user_id': targetUserId,
    'rows': rows.toJson(),
    'rest': rest?.tables,
  };

  String encode() => jsonEncode(toJson());

  static GuestAccountSnapshot? tryDecode(String? raw) {
    if (raw == null || raw.trim().isEmpty) return null;
    try {
      final decoded = jsonDecode(raw);
      if (decoded is! Map) return null;
      final snapshot = GuestAccountSnapshot.fromJson(
        decoded.cast<String, dynamic>(),
      );
      return snapshot.guestUserId.isEmpty ? null : snapshot;
    } catch (_) {
      return null;
    }
  }
}

/// Writes needed to bring a destination up to date with a guest snapshot.
@immutable
class GuestMergePlan {
  const GuestMergePlan({
    this.favoritePlayers = const [],
    this.favoriteEvents = const [],
    this.folders = const [],
    this.savedAnalyses = const [],
    this.bookSubscriptions = const [],
    this.engineSettings,
    this.notificationPreferences,
  });

  /// Upserted with `onConflict: user_id,player_name, ignoreDuplicates`.
  final List<GuestMergeRow> favoritePlayers;

  /// Upserted with `onConflict: user_id,event_id, ignoreDuplicates`.
  final List<GuestMergeRow> favoriteEvents;

  /// Parents always precede children. Upserted on `id`, ignoring duplicates.
  final List<GuestMergeRow> folders;

  /// Upserted on `id`, ignoring duplicates.
  final List<GuestMergeRow> savedAnalyses;
  final List<GuestMergeRow> bookSubscriptions;

  /// Only present when the destination has no settings row of its own.
  final GuestMergeRow? engineSettings;
  final GuestMergeRow? notificationPreferences;

  factory GuestMergePlan.fromTables(Map<String, List<GuestMergeRow>> tables) {
    List<GuestMergeRow> of(String table) => tables[table] ?? const [];
    return GuestMergePlan(
      favoritePlayers: of('user_favorite_players'),
      favoriteEvents: of('user_favorite_events'),
      bookSubscriptions: of('book_subscriptions'),
      engineSettings: of('user_engine_settings').firstOrNull,
      notificationPreferences: of('user_notification_preferences').firstOrNull,
      folders: of('user_folders'),
      savedAnalyses: of('user_saved_analyses'),
    );
  }

  /// The rows by table, in the order they are written: a game needs its
  /// folder.
  Map<String, List<GuestMergeRow>> get tables => {
    'user_favorite_players': favoritePlayers,
    'user_favorite_events': favoriteEvents,
    'book_subscriptions': bookSubscriptions,
    'user_engine_settings': [if (engineSettings case final row?) row],
    'user_notification_preferences': [
      if (notificationPreferences case final row?) row,
    ],
    'user_folders': folders,
    'user_saved_analyses': savedAnalyses,
  };

  GuestMergePlan withRows(String table, List<GuestMergeRow> rows) =>
      GuestMergePlan.fromTables({...tables, table: rows});

  int get writeCount =>
      favoritePlayers.length +
      favoriteEvents.length +
      folders.length +
      savedAnalyses.length +
      bookSubscriptions.length +
      (engineSettings == null ? 0 : 1) +
      (notificationPreferences == null ? 0 : 1);

  bool get isEmpty => writeCount == 0;
}

/// What of a plan the account still lacks, and the first thing that went wrong.
typedef GuestMergeWrite = ({GuestMergePlan left, Object? error});

/// Deterministic, RFC 4122 shaped (name-based, v5 style) id for the copy of a
/// guest row in [targetUserId]'s account. The same guest row always maps to
/// the same destination id, so a retried merge collides with its own earlier
/// write instead of creating a second copy, and distinct guest rows stay
/// distinct documents.
String deriveGuestMergeRowId({
  required String targetUserId,
  required String guestRowId,
}) {
  final digest = sha1.convert(
    utf8.encode('chessever-guest-merge:$targetUserId:$guestRowId'),
  );
  final bytes = digest.bytes.sublist(0, 16);
  bytes[6] = (bytes[6] & 0x0f) | 0x50;
  bytes[8] = (bytes[8] & 0x3f) | 0x80;
  final hex = bytes.map((b) => b.toRadixString(16).padLeft(2, '0')).join();
  return '${hex.substring(0, 8)}-${hex.substring(8, 12)}-'
      '${hex.substring(12, 16)}-${hex.substring(16, 20)}-${hex.substring(20)}';
}

/// How long the website's sign-in, which leaves the page, may take.
const kGuestMergeRedirectWindow = Duration(minutes: 15);

/// How long a copy without an owner is kept. It is never delivered.
const kGuestMergeUnownedLifetime = Duration(days: 30);

/// [copies] once [targetUserId] is signed in: the copy that is certainly theirs
/// gets them as its owner, and what nobody can claim any more is dropped.
///
/// Certain is only the sign-in that started from that very guest. In the same
/// run of the app that is [fromGuestId]. After the website's redirect it is the
/// guest who left the page last, for [kGuestMergeRedirectWindow].
List<GuestAccountSnapshot> assignGuestCopies(
  List<GuestAccountSnapshot> copies, {
  required String targetUserId,
  required String? fromGuestId,
  required DateTime now,
}) {
  Duration age(GuestAccountSnapshot copy) => now.difference(copy.capturedAt);
  var guestId = fromGuestId;
  if (guestId == null) {
    final left = [
      for (final copy in copies)
        if (copy.leavesPage &&
            copy.targetUserId == null &&
            !age(copy).isNegative &&
            age(copy) < kGuestMergeRedirectWindow)
          copy,
    ]..sort((a, b) => b.capturedAt.compareTo(a.capturedAt));
    guestId = left.firstOrNull?.guestUserId;
  }
  return [
    for (final copy in copies)
      // Linked in place: the guest is the account, and has it all.
      if (copy.guestUserId != targetUserId)
        if (copy.targetUserId != null)
          copy
        else if (copy.guestUserId == guestId)
          copy.ownedBy(targetUserId)
        else if (age(copy).abs() < kGuestMergeUnownedLifetime)
          copy,
  ];
}

/// [plan] after the account turned out to have a folder like [folder] already,
/// made since the plan was: its own Likes take the guest's likes, and any
/// other folder gets a free name.
GuestMergePlan resolveGuestFolderClash(
  GuestMergePlan plan,
  GuestMergeRow folder,
  List<GuestMergeRow> accountFolders,
) {
  final likes = accountFolders.where(_isLikedGamesFolder).firstOrNull;
  if (_isLikedGamesFolder(folder) && likes != null) {
    List<GuestMergeRow> moved(List<GuestMergeRow> rows, String column) => [
      for (final row in rows)
        row[column] == folder['id'] ? {...row, column: likes['id']} : row,
    ];
    return plan
        .withRows(
          'user_folders',
          moved([
            for (final row in plan.folders)
              if (row['id'] != folder['id']) row,
          ], 'parent_id'),
        )
        .withRows(
          'user_saved_analyses',
          moved(plan.savedAnalyses, 'folder_id'),
        );
  }
  final taken = {
    for (final row in accountFolders) _text(row['name']),
    for (final row in plan.folders)
      if (row['id'] != folder['id']) _text(row['name']),
  };
  return plan.withRows('user_folders', [
    for (final row in plan.folders)
      row['id'] == folder['id']
          ? {...row, 'name': _unusedFolderName(_text(row['name']), taken)}
          : row,
  ]);
}

/// Whether the guest worked on [game] beyond keeping it.
bool _hasOwnWork(GuestMergeRow game) {
  bool filled(Object? value) => switch (value) {
    final String text => text.trim().isNotEmpty,
    final Map map => map.isNotEmpty,
    final List list => list.isNotEmpty,
    _ => false,
  };
  final chess = game['chess_game'];
  final moves = chess is Map ? chess['m'] : null;
  return filled(game['notes']) ||
      filled(game['variation_comments']) ||
      filled(game['move_nags']) ||
      (moves is List && moves.any((m) => m is Map && filled(m['v'])));
}

bool _isLikedGamesFolder(GuestMergeRow row) => row['is_liked_games'] == true;

/// [name] when nobody holds it yet, else the first free "[name] N" from 2.
/// Claims the result in [taken].
String _unusedFolderName(String name, Set<String> taken) {
  if (taken.add(name)) return name;
  for (var n = 2; ; n++) {
    final candidate = '$name $n';
    if (taken.add(candidate)) return candidate;
  }
}

/// The folders every account is given, beside its Likes.
const _defaultFolderNames = {'my folder', 'my database', 'my subdatabase'};

/// Whether [row] was given to the guest rather than made by them.
bool _isDefaultFolder(GuestMergeRow row) =>
    _isLikedGamesFolder(row) ||
    _defaultFolderNames.contains(_text(row['name']).toLowerCase());

/// Where games go whose own folder cannot come along: "My Database", or else
/// any database. Never one that others follow, for they would hear of every
/// game.
String? _homeFor(List<GuestMergeRow> accountFolders) {
  final byId = {for (final row in accountFolders) _text(row['id']): row};
  bool isShared(GuestMergeRow folder) {
    final seen = <String>{};
    for (GuestMergeRow? at = folder; at != null;) {
      if (_text(at['share_token']).isNotEmpty) return true;
      final parent = _text(at['parent_id']);
      at = seen.add(parent) ? byId[parent] : null;
    }
    return false;
  }

  final open = [
    for (final row in accountFolders)
      if (!_isLikedGamesFolder(row) && !isShared(row)) row,
  ];
  final home =
      open
          .where((row) => _text(row['name']).toLowerCase() == 'my database')
          .firstOrNull ??
      open.where((row) => row['node_type'] == 'database').firstOrNull;
  return home == null ? null : _text(home['id']);
}

/// [plan] without [folder], which the server refuses for good: its games go to
/// the account's "My Database", and folders in it to the top. Null when the
/// account has no place for the games.
GuestMergePlan? moveOutOfGuestFolder(
  GuestMergePlan plan,
  GuestMergeRow folder,
  List<GuestMergeRow> accountFolders,
) {
  final id = folder['id'];
  final home = _homeFor(accountFolders);
  if (home == null && plan.savedAnalyses.any((row) => row['folder_id'] == id)) {
    return null;
  }
  return plan
      .withRows('user_folders', [
        for (final row in plan.folders)
          if (row['id'] != id)
            row['parent_id'] == id ? {...row, 'parent_id': null} : row,
      ])
      .withRows('user_saved_analyses', [
        for (final row in plan.savedAnalyses)
          row['folder_id'] == id ? {...row, 'folder_id': home} : row,
      ]);
}

GuestMergeRow _copyColumns(GuestMergeRow row) => {
  for (final entry in row.entries)
    if (!kGuestMergeNeverCopiedColumns.contains(entry.key))
      entry.key: entry.value,
};

/// Plans an idempotent merge of [snapshot] into the destination account.
///
/// * Relationship records (favourites, shared-book subscriptions, likes) are
///   merged: when the destination already holds the same relationship, the
///   destination record is kept and the guest copy is not written twice.
/// * Documents (folders, saved analyses) are copied under deterministic ids,
///   so a retry is a no-op and two guest documents never collapse into one.
/// * The Likes collection is matched by its `is_liked_games` flag, never by
///   its display name. The folders every account is given are matched to the
///   destination's own, and an empty one is not copied, so a merge never
///   creates a second one.
/// * Settings rows are written only when the destination has none: destination
///   preferences always win.
/// * There is no quota here. A merge that leaves the account over a free limit
///   keeps every record; trimming to fit would be data loss.
GuestMergePlan planGuestAccountMerge({
  required GuestAccountSnapshot snapshot,
  required GuestAccountRows destination,
  required String targetUserId,
}) {
  final target = targetUserId.trim();
  if (target.isEmpty || target == snapshot.guestUserId) {
    return const GuestMergePlan();
  }
  final rows = snapshot.rows;

  // Favourite players: fide_id first, exact player_name as the fallback key
  // (the same key the table's upsert conflict target uses).
  final destFideIds = {
    for (final row in destination.favoritePlayers)
      if (_text(row['fide_id']).isNotEmpty) _text(row['fide_id']),
  };
  final destPlayerNames = {
    for (final row in destination.favoritePlayers) _text(row['player_name']),
  };
  final favoritePlayers = <GuestMergeRow>[];
  for (final row in rows.favoritePlayers) {
    final fideId = _text(row['fide_id']);
    final name = _text(row['player_name']);
    if (name.isEmpty) continue;
    if (fideId.isNotEmpty && !destFideIds.add(fideId)) continue;
    if (!destPlayerNames.add(name)) continue;
    favoritePlayers.add({
      'user_id': target,
      'fide_id': fideId.isEmpty ? null : fideId,
      'player_name': name,
      'metadata': row['metadata'],
    });
  }

  final destEventIds = {
    for (final row in destination.favoriteEvents) _text(row['event_id']),
  };
  final favoriteEvents = <GuestMergeRow>[];
  for (final row in rows.favoriteEvents) {
    final eventId = _text(row['event_id']);
    if (eventId.isEmpty || !destEventIds.add(eventId)) continue;
    favoriteEvents.add({
      'user_id': target,
      'event_id': eventId,
      'event_name': row['event_name'],
      'metadata': row['metadata'],
    });
  }

  // Folders, parents before children.
  final destFolderIds = {
    for (final row in destination.folders) _text(row['id']),
  };
  final destLiked = destination.folders.where(_isLikedGamesFolder).firstOrNull;
  final guestFoldersById = {
    for (final row in rows.folders)
      if (_text(row['id']).isNotEmpty) _text(row['id']): row,
  };
  // `user_folders` is UNIQUE(user_id, name) across the whole tree. A copied
  // guest folder whose name the destination already uses would fail the
  // write with 23505 and abort the merge before any analysis is carried
  // (CHESSEVER-1Z7), so the copy takes the first free "<name> N".
  final takenFolderNames = {
    for (final row in destination.folders) _text(row['name']),
  };
  final folderIdMap = <String, String>{};
  final likedFolderIds = <String>{};
  final folders = <GuestMergeRow>[];
  final visiting = <String>{};

  String? mapFolder(String guestId) {
    final known = folderIdMap[guestId];
    if (known != null) return known;
    final row = guestFoldersById[guestId];
    if (row == null || !visiting.add(guestId)) return null; // missing or cycle
    try {
      final guestParent = _text(row['parent_id']);
      final parentId = guestParent.isEmpty ? null : mapFolder(guestParent);
      final name = _text(row['name']);
      final liked = _isLikedGamesFolder(row);
      if (liked) likedFolderIds.add(guestId);

      String? existing;
      if (liked && destLiked != null) {
        existing = _text(destLiked['id']);
      } else if (!liked &&
          (isPermanentLibraryFolderName(name) || _isDefaultFolder(row))) {
        existing =
            destination.folders
                .where(
                  (dest) =>
                      !_isLikedGamesFolder(dest) &&
                      _text(dest['name']).toLowerCase() == name.toLowerCase() &&
                      (_text(dest['parent_id']).isEmpty
                          ? parentId == null
                          : _text(dest['parent_id']) == parentId),
                )
                .map((dest) => _text(dest['id']))
                .firstOrNull;
      }
      if (existing != null && existing.isNotEmpty) {
        return folderIdMap[guestId] = existing;
      }

      final derived = deriveGuestMergeRowId(
        targetUserId: target,
        guestRowId: guestId,
      );
      folderIdMap[guestId] = derived;
      if (destFolderIds.add(derived)) {
        folders.add({
          ..._copyColumns(row),
          'id': derived,
          'user_id': target,
          'parent_id': parentId,
          'name': _unusedFolderName(name, takenFolderNames),
        });
      }
      return derived;
    } finally {
      visiting.remove(guestId);
    }
  }

  // A default folder comes along only for what is in it.
  final holdsSomething = <String>{};
  void keep(String guestId) {
    final row = guestFoldersById[guestId];
    if (row == null || !holdsSomething.add(guestId)) return;
    keep(_text(row['parent_id']));
  }

  for (final row in rows.savedAnalyses) {
    keep(_text(row['folder_id']));
  }
  for (final MapEntry(key: guestId, value: row) in guestFoldersById.entries) {
    if (!_isDefaultFolder(row)) keep(guestId);
  }
  guestFoldersById.keys.where(holdsSomething.contains).forEach(mapFolder);

  // Saved analyses. A like the destination already has (same source game in
  // its Likes collection) is the same relationship, so it is merged.
  final destAnalysisIds = {
    for (final row in destination.savedAnalyses) _text(row['id']),
  };
  final destLikedId = destLiked == null ? null : _text(destLiked['id']);
  final destLikedGameIds = {
    for (final row in destination.savedAnalyses)
      if (destLikedId != null &&
          _text(row['folder_id']) == destLikedId &&
          _text(row['source_game_id']).isNotEmpty)
        _text(row['source_game_id']),
  };
  final savedAnalyses = <GuestMergeRow>[];
  for (final row in rows.savedAnalyses) {
    final guestId = _text(row['id']);
    if (guestId.isEmpty) continue;
    final guestFolder = _text(row['folder_id']);
    final isLike = likedFolderIds.contains(guestFolder);
    final sourceGameId = _text(row['source_game_id']);
    if (isLike && sourceGameId.isNotEmpty) {
      final mappedToDestLikes = folderIdMap[guestFolder] == destLikedId;
      if (mappedToDestLikes && !destLikedGameIds.add(sourceGameId)) continue;
    }
    if (!isLike && sourceGameId.isNotEmpty && !_hasOwnWork(row)) {
      // Saved again by hand since, in the same place.
      final folder = folderIdMap[guestFolder];
      if (destination.savedAnalyses.any(
        (own) =>
            folder != null &&
            _text(own['folder_id']) == folder &&
            _text(own['source_game_id']) == sourceGameId,
      )) {
        continue;
      }
    }
    final derived = deriveGuestMergeRowId(
      targetUserId: target,
      guestRowId: guestId,
    );
    if (!destAnalysisIds.add(derived)) continue;
    savedAnalyses.add({
      ..._copyColumns(row),
      'id': derived,
      'user_id': target,
      // The guest's folders could not be read: their games still come along.
      'folder_id': folderIdMap[guestFolder] ?? _homeFor(destination.folders),
      // Lists sort by these times: a file's games keep their order.
      for (final column in const ['created_at', 'updated_at'])
        if (row[column] != null) column: row[column],
    });
  }

  final destBookIds = {
    for (final row in destination.bookSubscriptions) _text(row['folder_id']),
  };
  final bookSubscriptions = <GuestMergeRow>[];
  for (final row in rows.bookSubscriptions) {
    final folderId = _text(row['folder_id']);
    if (folderId.isEmpty || !destBookIds.add(folderId)) continue;
    bookSubscriptions.add({'folder_id': folderId, 'subscriber_id': target});
  }

  GuestMergeRow? settingsRow(GuestMergeRow? guest, GuestMergeRow? dest) {
    if (guest == null || dest != null) return null;
    return {..._copyColumns(guest), 'user_id': target};
  }

  return GuestMergePlan(
    favoritePlayers: favoritePlayers,
    favoriteEvents: favoriteEvents,
    folders: folders,
    savedAnalyses: savedAnalyses,
    bookSubscriptions: bookSubscriptions,
    engineSettings: settingsRow(
      rows.engineSettings,
      destination.engineSettings,
    ),
    notificationPreferences: settingsRow(
      rows.notificationPreferences,
      destination.notificationPreferences,
    ),
  );
}
