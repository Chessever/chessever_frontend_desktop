import 'dart:io';
import 'package:chessever/web/shims/isolate.dart';

import 'package:flutter/foundation.dart';
import 'package:crypto/crypto.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:path/path.dart' as p;

import 'package:chessever/desktop/services/local_chess_file_scanner.dart';
import 'package:chessever/desktop/services/local_pgn_rename.dart';
import 'package:chessever/repository/sqlite/app_database.dart';
import 'package:chessever/utils/host_platform.dart';

const Object _localLibraryUnset = Object();
const String playerWorkspaceLocalLibraryGroupPrefix = 'player-workspace:';
const String playerWorkspaceCombinedSourceKey = 'combined';

String? playerWorkspaceIdFromLocalLibraryGroupId(String? groupId) {
  final clean = groupId?.trim();
  if (clean == null ||
      !clean.startsWith(playerWorkspaceLocalLibraryGroupPrefix)) {
    return null;
  }
  final playerId = clean.substring(
    playerWorkspaceLocalLibraryGroupPrefix.length,
  );
  return playerId.isEmpty ? null : playerId;
}

/// Library is a view of the registry. Prepare still needs its registrations
/// for source lookup, access checks and profile cleanup. Filter before grouping
/// so a profile cannot reappear as a folder, a shortcut or a search result.
List<LocalLibraryEntry> libraryCatalogLocalEntries(
  List<LocalLibraryEntry> entries,
) {
  return entries
      .where((entry) => !localLibraryEntryBelongsToPlayerWorkspace(entry))
      .toList(growable: false);
}

bool localLibraryEntryBelongsToPlayerWorkspace(LocalLibraryEntry entry) =>
    playerWorkspaceIdFromLocalLibraryGroupId(entry.groupId) != null ||
    entry.playerWorkspaceSource?.trim().isNotEmpty == true ||
    localLibraryPathBelongsToPlayerWorkspace(entry.path);

// Legacy registrations may lack metadata. Match the managed directory on
// either OS, never a PGN name (users can import exports).
bool localLibraryPathBelongsToPlayerWorkspace(String path) =>
    _workspaceFile.hasMatch(p.posix.normalize(path.replaceAll(r'\', '/')));

final _workspaceFile = RegExp(
  r'(?:^|/)player-workspace/[^/]+/[^/]+',
  caseSensitive: false,
);

/// Whether [entry] is the generated Combined database for a Players folder.
///
/// New entries carry an explicit source key. The filename fallback keeps
/// registries written by older app versions correctly ordered.
bool localLibraryEntryIsPlayerWorkspaceCombined(LocalLibraryEntry entry) {
  if (entry.playerWorkspaceSource == playerWorkspaceCombinedSourceKey) {
    return true;
  }
  if (entry.playerWorkspaceSource != null) return false;
  final stem = p.basenameWithoutExtension(entry.path).trim().toLowerCase();
  return stem == playerWorkspaceCombinedSourceKey ||
      stem.startsWith('${playerWorkspaceCombinedSourceKey}_') ||
      stem.startsWith('$playerWorkspaceCombinedSourceKey-');
}

/// Persisted user-registered local PGN folders. Each entry represents a
/// directory on disk the user treats as a chess "database" — games saved
/// here are written as individual `.pgn` files and remain on the user's
/// machine independent of the cloud library.
@immutable
class LocalLibraryEntry {
  const LocalLibraryEntry({
    required this.path,
    required this.addedAt,
    this.gameCount,
    this.indexedAt,
    this.groupId,
    this.groupLabel,
    this.playerWorkspaceSource,
    this.hiddenFromSaveList = false,
  });

  factory LocalLibraryEntry.fromJson(Map<String, dynamic> json) {
    final path = json['path'] as String;
    final explicitGroupId = _stringOrNull(json['groupId']);
    final explicitGroupLabel = _stringOrNull(json['groupLabel']);
    final inferredGroup = _inferPlayerWorkspaceGroup(path);
    return LocalLibraryEntry(
      path: path,
      addedAt:
          DateTime.tryParse(json['addedAt'] as String? ?? '') ?? DateTime.now(),
      gameCount: _jsonInt(json['gameCount']),
      indexedAt: _jsonDateTime(json['indexedAt']),
      groupId: explicitGroupId ?? inferredGroup?.id,
      groupLabel: explicitGroupLabel ?? inferredGroup?.label,
      playerWorkspaceSource: _stringOrNull(json['playerWorkspaceSource']),
      hiddenFromSaveList: json['hiddenFromSaveList'] == true,
    );
  }

  final String path;
  final DateTime addedAt;
  final int? gameCount;
  final DateTime? indexedAt;
  final String? groupId;
  final String? groupLabel;
  final String? playerWorkspaceSource;

  /// The user took it out of the places offered when saving a game. It stays
  /// in the Library.
  final bool hiddenFromSaveList;

  String get displayName {
    return localChessDatabaseDisplayNameForPath(path);
  }

  LocalLibraryEntry copyWith({
    String? path,
    DateTime? addedAt,
    Object? gameCount = _localLibraryUnset,
    Object? indexedAt = _localLibraryUnset,
    Object? groupId = _localLibraryUnset,
    Object? groupLabel = _localLibraryUnset,
    Object? playerWorkspaceSource = _localLibraryUnset,
    bool? hiddenFromSaveList,
  }) {
    return LocalLibraryEntry(
      path: path ?? this.path,
      addedAt: addedAt ?? this.addedAt,
      gameCount:
          identical(gameCount, _localLibraryUnset)
              ? this.gameCount
              : gameCount as int?,
      indexedAt:
          identical(indexedAt, _localLibraryUnset)
              ? this.indexedAt
              : indexedAt as DateTime?,
      groupId:
          identical(groupId, _localLibraryUnset)
              ? this.groupId
              : groupId as String?,
      groupLabel:
          identical(groupLabel, _localLibraryUnset)
              ? this.groupLabel
              : groupLabel as String?,
      playerWorkspaceSource:
          identical(playerWorkspaceSource, _localLibraryUnset)
              ? this.playerWorkspaceSource
              : playerWorkspaceSource as String?,
      hiddenFromSaveList: hiddenFromSaveList ?? this.hiddenFromSaveList,
    );
  }

  Map<String, dynamic> toJson() {
    return <String, dynamic>{
      'path': path,
      'addedAt': addedAt.toIso8601String(),
      if (gameCount != null) 'gameCount': gameCount,
      if (indexedAt != null) 'indexedAt': indexedAt!.toIso8601String(),
      if (groupId != null) 'groupId': groupId,
      if (groupLabel != null) 'groupLabel': groupLabel,
      if (playerWorkspaceSource != null)
        'playerWorkspaceSource': playerWorkspaceSource,
      if (hiddenFromSaveList) 'hiddenFromSaveList': true,
    };
  }

  @override
  bool operator ==(Object other) {
    return identical(this, other) ||
        other is LocalLibraryEntry &&
            path == other.path &&
            addedAt == other.addedAt &&
            gameCount == other.gameCount &&
            indexedAt == other.indexedAt &&
            groupId == other.groupId &&
            groupLabel == other.groupLabel &&
            playerWorkspaceSource == other.playerWorkspaceSource &&
            hiddenFromSaveList == other.hiddenFromSaveList;
  }

  @override
  int get hashCode => Object.hash(
    path,
    addedAt,
    gameCount,
    indexedAt,
    groupId,
    groupLabel,
    playerWorkspaceSource,
    hiddenFromSaveList,
  );
}

@immutable
class LocalLibraryEntryMetadata {
  const LocalLibraryEntryMetadata({
    this.gameCount,
    this.indexedAt,
    this.groupId,
    this.groupLabel,
    this.playerWorkspaceSource,
  });

  factory LocalLibraryEntryMetadata.playerWorkspace({
    required String playerId,
    required String playerName,
    int? gameCount,
    DateTime? indexedAt,
    String? playerWorkspaceSource,
  }) {
    final cleanId = playerId.trim();
    final cleanName = playerName.trim();
    return LocalLibraryEntryMetadata(
      gameCount: gameCount,
      indexedAt: indexedAt,
      groupId:
          cleanId.isEmpty
              ? null
              : '$playerWorkspaceLocalLibraryGroupPrefix$cleanId',
      groupLabel: cleanName.isEmpty ? 'Player databases' : cleanName,
      playerWorkspaceSource: _stringOrNull(playerWorkspaceSource),
    );
  }

  final int? gameCount;
  final DateTime? indexedAt;
  final String? groupId;
  final String? groupLabel;
  final String? playerWorkspaceSource;
}

@immutable
class LocalLibraryRegistryState {
  const LocalLibraryRegistryState({
    this.entries = const <LocalLibraryEntry>[],
    this.loaded = false,
  });

  final List<LocalLibraryEntry> entries;
  final bool loaded;

  LocalLibraryRegistryState copyWith({
    List<LocalLibraryEntry>? entries,
    bool? loaded,
  }) {
    return LocalLibraryRegistryState(
      entries: entries ?? this.entries,
      loaded: loaded ?? this.loaded,
    );
  }
}

class LocalLibraryRegistryNotifier
    extends StateNotifier<LocalLibraryRegistryState> {
  LocalLibraryRegistryNotifier(this._db)
    : super(const LocalLibraryRegistryState()) {
    _hydration = _hydrate();
  }

  static const String _kvKey = 'desktop.local_libraries.v1';

  final AppDatabase _db;
  late final Future<void> _hydration;

  /// Admission must distinguish retained databases from new file imports
  /// after a reload, before a persisted registry has finished loading.
  Future<void> get hydrated => _hydration;
  Future<void> _mutations = Future<void>.value();

  Future<T> _queue<T>(Future<T> Function() action) {
    final result = _mutations.then((_) => action());
    _mutations = result.then<void>(
      (_) {},
      onError: (Object _, StackTrace __) {},
    );
    return result;
  }

  Future<void> _hydrate() async {
    try {
      final raw = await _db.getJson<List<dynamic>>(_kvKey);
      final entries = <LocalLibraryEntry>[];
      if (raw != null) {
        for (final item in raw) {
          if (item is Map) {
            try {
              entries.add(
                LocalLibraryEntry.fromJson(item.cast<String, dynamic>()),
              );
            } catch (_) {}
          }
        }
      }
      // Recover only our exact interrupted move, never infer identity from a
      // filename belonging to some unrelated replacement file.
      try {
        final rawPending = await _db.getJson<Object>(
          'desktop.local_library_rename.v1',
        );
        final pending = rawPending is Map ? rawPending : null;
        final from = pending?['from'] as String?;
        final to = pending?['to'] as String?;
        final hash = pending?['sha256'] as String?;
        if (from != null &&
            to != null &&
            hash != null &&
            !File(from).existsSync() &&
            File(to).existsSync() &&
            await _fileSha256(to) == hash) {
          final index = entries.indexWhere(
            (e) => _canonical(e.path) == _canonical(from),
          );
          if (index >= 0) {
            entries[index] = entries[index].copyWith(path: to);
            await _db.setJson(_kvKey, entries.map((e) => e.toJson()).toList());
          }
        } else if (from != null &&
            to != null &&
            File(from).existsSync() &&
            File(from).lengthSync() > 0 &&
            File(to).existsSync() &&
            File(to).lengthSync() == 0) {
          // Only the empty file that takes the new name on some disks was
          // made (local_pgn_move_native.dart). It would block the next try.
          File(to).deleteSync();
        }
        if (pending != null && pending.isNotEmpty) {
          await _db.setJson(
            'desktop.local_library_rename.v1',
            <String, String>{},
          );
        }
      } catch (e) {
        if (kDebugMode) debugPrint('LocalLibraryRegistry rename recovery: $e');
      }
      if (!mounted) return;
      state = state.copyWith(entries: entries, loaded: true);
    } catch (e) {
      if (!mounted) return;
      state = state.copyWith(loaded: true);
      if (kDebugMode) {
        debugPrint('LocalLibraryRegistry hydrate failed: $e');
      }
    }
  }

  Future<void> _persist(List<LocalLibraryEntry> entries) async {
    try {
      await _db.setJson(_kvKey, entries.map((e) => e.toJson()).toList());
    } catch (e) {
      if (kDebugMode) {
        debugPrint('LocalLibraryRegistry persist failed: $e');
      }
    }
  }

  /// Register [path] as a local database root. No-op if already registered.
  /// Returns the (possibly normalized) entry path.
  Future<String> register(String path) async {
    final entries = await registerAll(<String>[path]);
    return entries.isEmpty ? path : entries.first.path;
  }

  /// Register every opened local PGN/file/folder as a removable My Databases item.
  /// Duplicate paths preserve the original entry and insertion time.
  Future<List<LocalLibraryEntry>> registerAll(
    List<String> paths, {
    Map<String, LocalLibraryEntryMetadata> metadataByPath = const {},
  }) => _queue(() => _registerAll(paths, metadataByPath: metadataByPath));

  Future<List<LocalLibraryEntry>> _registerAll(
    List<String> paths, {
    Map<String, LocalLibraryEntryMetadata> metadataByPath = const {},
  }) async {
    await _hydration;
    if (paths.isEmpty) return const <LocalLibraryEntry>[];

    final normalizedMetadata = <String, LocalLibraryEntryMetadata>{};
    for (final entry in metadataByPath.entries) {
      final normalized = _canonical(entry.key);
      if (normalized.isNotEmpty) normalizedMetadata[normalized] = entry.value;
    }

    final next = <LocalLibraryEntry>[...state.entries];
    final registered = <LocalLibraryEntry>[];
    var changed = false;
    for (final path in paths) {
      final normalized = _canonical(path);
      if (normalized.isEmpty) continue;
      final metadata = normalizedMetadata[normalized];
      final inferredGroup = _inferPlayerWorkspaceGroup(path);
      final hit = next.indexWhere((e) => _canonical(e.path) == normalized);
      if (hit >= 0) {
        final updated = _entryWithMetadata(
          next[hit],
          metadata,
          inferredGroup: inferredGroup,
        );
        if (updated != next[hit]) {
          next[hit] = updated;
          changed = true;
        }
        registered.add(updated);
        continue;
      }
      final entry = LocalLibraryEntry(
        path: path,
        addedAt: DateTime.now(),
        gameCount: metadata?.gameCount,
        indexedAt: metadata?.indexedAt,
        groupId: metadata?.groupId ?? inferredGroup?.id,
        groupLabel: metadata?.groupLabel ?? inferredGroup?.label,
        playerWorkspaceSource: metadata?.playerWorkspaceSource,
      );
      next.add(entry);
      registered.add(entry);
      changed = true;
    }

    if (changed) {
      state = state.copyWith(entries: next);
      await _persist(next);
    }
    return registered;
  }

  /// Drop [path] from the registry. Files on disk are not touched.
  Future<void> unregister(String path) => _queue(() => _unregister(path));

  Future<void> _unregister(String path) async {
    await _hydration;
    final normalized = _canonical(path);
    final next = state.entries
        .where((e) => _canonical(e.path) != normalized)
        .toList(growable: false);
    if (next.length == state.entries.length) return;
    state = state.copyWith(entries: next);
    await _persist(next);
  }

  /// Stop offering [path] when saving a game, or offer it again. The file and
  /// its place in the Library do not change.
  Future<void> setHiddenFromSaveList(String path, {required bool hidden}) =>
      _queue(() async {
        await _hydration;
        final normalized = _canonical(path);
        final index = state.entries.indexWhere(
          (e) => _canonical(e.path) == normalized,
        );
        if (index < 0 || state.entries[index].hiddenFromSaveList == hidden) {
          return;
        }
        final next = [...state.entries];
        next[index] = next[index].copyWith(hiddenFromSaveList: hidden);
        state = state.copyWith(entries: next);
        await _persist(next);
      });

  /// Drop every registered local database that belongs to a Players workspace.
  ///
  /// [paths] lets callers remove legacy entries whose persisted group id was
  /// inferred from the on-disk player directory rather than the stable player id.
  Future<void> unregisterPlayerWorkspace(
    String playerId, {
    Iterable<String> paths = const <String>[],
  }) => _queue(() => _unregisterPlayerWorkspace(playerId, paths: paths));

  Future<void> _unregisterPlayerWorkspace(
    String playerId, {
    Iterable<String> paths = const <String>[],
  }) async {
    await _hydration;
    final cleanPlayerId = playerId.trim();
    final groupId =
        cleanPlayerId.isEmpty
            ? null
            : '$playerWorkspaceLocalLibraryGroupPrefix$cleanPlayerId';
    final canonicalPaths =
        paths.map(_canonical).where((path) => path.isNotEmpty).toSet();
    final parentDirs = <String>{
      for (final path in canonicalPaths) _canonical(p.dirname(path)),
    }..removeWhere((path) => path.isEmpty || path == '.');
    if (groupId == null && canonicalPaths.isEmpty && parentDirs.isEmpty) return;

    bool belongsToPlayerWorkspace(LocalLibraryEntry entry) {
      final entryGroupId = entry.groupId?.trim();
      if (groupId != null && entryGroupId == groupId) return true;
      final canonicalPath = _canonical(entry.path);
      if (canonicalPaths.contains(canonicalPath)) return true;
      for (final dir in parentDirs) {
        if (canonicalPath == dir || p.isWithin(dir, canonicalPath)) {
          return true;
        }
      }
      return false;
    }

    final next = state.entries
        .where((entry) => !belongsToPlayerWorkspace(entry))
        .toList(growable: false);
    if (next.length == state.entries.length) return;
    state = state.copyWith(entries: next);
    await _persist(next);
  }

  /// Caller holds the local PGN write queue and refuses sources retained by
  /// Board/workspace/child windows. Keep metadata and bytes, change only identity.
  Future<String> renamePgn(
    String path,
    String name, {
    void Function()? ensureUnused,
  }) => _queue(() async {
    await _hydration;
    final index = state.entries.indexWhere(
      (e) => _canonical(e.path) == _canonical(path),
    );
    if (index < 0) {
      throw StateError('This database is no longer in your library.');
    }
    final entry = state.entries[index];
    if (entry.groupId != null || entry.playerWorkspaceSource != null) {
      throw StateError('Generated player databases cannot be renamed.');
    }
    final destination = localPgnRenameDestination(entry.path, name);
    if (p.normalize(destination) == p.normalize(entry.path)) return entry.path;
    if (_canonical(destination) == _canonical(entry.path)) {
      throw const FormatException(
        'Choose a name that differs by more than letter case.',
      );
    }
    if (FileSystemEntity.typeSync(entry.path, followLinks: false) !=
        FileSystemEntityType.file) {
      throw FileSystemException(
        'The PGN is missing or is a symbolic link.',
        entry.path,
      );
    }
    if (FileSystemEntity.typeSync(destination, followLinks: false) !=
            FileSystemEntityType.notFound ||
        state.entries.any(
          (e) => _canonical(e.path) == _canonical(destination),
        )) {
      throw const FormatException(
        'A database with this filename already exists.',
      );
    }
    ensureUnused?.call();
    final next = [...state.entries];
    next[index] = entry.copyWith(path: destination);
    // A durable intent allows startup to finish a rename interrupted between
    // the filesystem move and registry commit, without ever replacing a PGN.
    final hash = await _fileSha256(entry.path);
    await _db.setJson('desktop.local_library_rename.v1', {
      'from': entry.path,
      'to': destination,
      'sha256': hash,
    });
    if (FileSystemEntity.typeSync(entry.path, followLinks: false) !=
            FileSystemEntityType.file ||
        await _fileSha256(entry.path) != hash) {
      throw StateError(
        'The PGN changed while preparing the rename. Please try again.',
      );
    }
    ensureUnused?.call();
    moveLocalPgnWithoutReplacing(entry.path, destination);
    try {
      await _db.setJson(_kvKey, next.map((e) => e.toJson()).toList());
    } catch (_) {
      moveLocalPgnWithoutReplacing(destination, entry.path);
      rethrow;
    }
    if (mounted) state = state.copyWith(entries: next);
    // The registry is already committed. Clearing intent is best-effort.
    try {
      await _db.setJson('desktop.local_library_rename.v1', <String, String>{});
    } catch (_) {}
    return destination;
  });

  String _canonical(String path) {
    final trimmed = path.trim();
    if (trimmed.isEmpty) return '';
    final normalized = p.normalize(trimmed);
    return hostIsWindows ? normalized.toLowerCase() : normalized;
  }

  LocalLibraryEntry _entryWithMetadata(
    LocalLibraryEntry entry,
    LocalLibraryEntryMetadata? metadata, {
    _InferredLocalLibraryGroup? inferredGroup,
  }) {
    if (metadata == null && inferredGroup == null) return entry;
    return entry.copyWith(
      gameCount: metadata?.gameCount ?? entry.gameCount,
      indexedAt: metadata?.indexedAt ?? entry.indexedAt,
      groupId: metadata?.groupId ?? entry.groupId ?? inferredGroup?.id,
      groupLabel:
          metadata?.groupLabel ?? entry.groupLabel ?? inferredGroup?.label,
      playerWorkspaceSource:
          metadata?.playerWorkspaceSource ?? entry.playerWorkspaceSource,
    );
  }
}

final localLibraryRegistryProvider = StateNotifierProvider<
  LocalLibraryRegistryNotifier,
  LocalLibraryRegistryState
>((ref) {
  return LocalLibraryRegistryNotifier(ref.watch(appDatabaseProvider));
});

int? _jsonInt(Object? value) {
  final parsed = switch (value) {
    int() => value,
    num() => value.toInt(),
    String() => int.tryParse(value),
    _ => null,
  };
  if (parsed == null || parsed < 0) return null;
  return parsed;
}

DateTime? _jsonDateTime(Object? value) {
  if (value is! String) return null;
  return DateTime.tryParse(value);
}

String? _stringOrNull(Object? value) {
  final clean = value?.toString().trim();
  return clean == null || clean.isEmpty ? null : clean;
}

@immutable
class _InferredLocalLibraryGroup {
  const _InferredLocalLibraryGroup({required this.id, required this.label});

  final String id;
  final String label;
}

_InferredLocalLibraryGroup? _inferPlayerWorkspaceGroup(String path) {
  final parts = p.split(p.normalize(path));
  final index = parts.lastIndexWhere((part) => part == 'player-workspace');
  if (index < 0 || index + 1 >= parts.length) return null;
  final directory = parts[index + 1].trim();
  if (directory.isEmpty) return null;
  return _InferredLocalLibraryGroup(
    id: '$playerWorkspaceLocalLibraryGroupPrefix$directory',
    label: _playerWorkspaceGroupLabel(directory),
  );
}

String _playerWorkspaceGroupLabel(String directory) {
  final withoutPrefix = directory.replaceFirst(RegExp(r'^player-\d+-'), '');
  final words = withoutPrefix
      .split(RegExp(r'[-_\s]+'))
      .map((part) => part.trim())
      .where((part) => part.isNotEmpty)
      .toList(growable: false);
  if (words.isEmpty) return 'Player databases';
  return words
      .map((word) => '${word[0].toUpperCase()}${word.substring(1)}')
      .join(' ');
}

/// Hashes a PGN off the UI isolate: multi-gigabyte databases would otherwise
/// spend seconds of main-isolate CPU per rename, twice.
Future<String> _fileSha256(String path) => Isolate.run(
  () async => (await sha256.bind(File(path).openRead()).first).toString(),
);
