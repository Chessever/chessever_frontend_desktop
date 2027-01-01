import 'dart:async';
import 'dart:math';
import 'package:chessever/repository/library/cloud_pgn_date.dart';
import 'package:chessever/repository/library/models/library_folder.dart';
import 'package:chessever/repository/library/models/saved_analysis.dart';
import 'package:chessever/repository/library/models/shared_book_preview.dart';
import 'package:chessever/repository/library/saved_game_order.dart';
import 'package:chessever/repository/liked_games/liked_analyses_query.dart';
import 'package:chessever/repository/supabase/base_repository.dart';
import 'package:chessever/screens/chessboard/analysis/chess_game.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

// Provider for library repository
final libraryRepositoryProvider = AutoDisposeProvider<LibraryRepository>(
  (ref) => LibraryRepository(),
);

/// Returns [rootFolderId] followed by every descendant folder id.
///
/// [folderRows] must contain at least `id` and `parent_id` keys. The helper is
/// cycle-safe so malformed parent links cannot recurse forever.
List<String> libraryFolderTreeIds(
  String rootFolderId,
  Iterable<Map<String, Object?>> folderRows,
) {
  final root = rootFolderId.trim();
  if (root.isEmpty) return const <String>[];

  final existingIds = <String>{};
  final childrenByParentId = <String, List<String>>{};

  for (final row in folderRows) {
    final id = row['id']?.toString().trim();
    if (id == null || id.isEmpty) continue;
    existingIds.add(id);

    final parentId = row['parent_id']?.toString().trim();
    if (parentId == null || parentId.isEmpty) continue;
    childrenByParentId.putIfAbsent(parentId, () => <String>[]).add(id);
  }

  if (!existingIds.contains(root)) return const <String>[];

  final result = <String>[];
  final seen = <String>{};
  void visit(String id) {
    if (!seen.add(id)) return;
    result.add(id);
    for (final childId in childrenByParentId[id] ?? const <String>[]) {
      visit(childId);
    }
  }

  visit(root);
  return result;
}

List<Map<String, Object?>> _libraryFolderRowsFromResponse(Object? response) {
  if (response is! Iterable) return const <Map<String, Object?>>[];
  return <Map<String, Object?>>[
    for (final row in response)
      if (row is Map)
        <String, Object?>{
          for (final entry in row.entries) entry.key.toString(): entry.value,
        },
  ];
}

class LibraryRepository extends BaseRepository {
  // ============ FOLDER METHODS ============

  /// Get all folders for the current user, ordered by order_index
  /// Only labels and stable source IDs for the publishing form, including owned descendants.
  Future<List<({String id, String title})>> getPublicationGameLabels(
    String folderId,
  ) => handleApiCall(() async {
    final userId = supabase.auth.currentUser?.id;
    if (userId == null) throw StateError('Sign in to edit game videos.');
    final folders = <Map<String, dynamic>>[];
    for (var offset = 0; ; offset += 500) {
      final page = await supabase
          .from('user_folders')
          .select('id,parent_id')
          .eq('user_id', userId)
          .order('id')
          .range(offset, offset + 499);
      folders.addAll(page);
      if (page.length < 500) break;
    }
    final ids = libraryFolderTreeIds(folderId, [
      for (final row in folders) Map<String, Object?>.from(row),
    ]);
    final games = <({String id, String title})>[];
    for (var at = 0; at < ids.length; at += 50) {
      final batch = ids.sublist(at, (at + 50).clamp(0, ids.length));
      for (var offset = 0; ; offset += 200) {
        final rows = await supabase
            .from('user_saved_analyses')
            .select('id,title')
            .eq('user_id', userId)
            .inFilter('folder_id', batch)
            .order('id')
            .range(offset, offset + 199);
        games.addAll([
          for (final row in rows)
            (
              id: row['id'] as String,
              title: row['title'] as String? ?? 'Untitled game',
            ),
        ]);
        if (games.length > 5000) {
          throw StateError('This collection has more than 5,000 games.');
        }
        if (rows.length < 200) break;
      }
    }
    return games;
  });

  Future<List<LibraryFolder>> getFolders() => handleApiCall(() async {
    final userId = supabase.auth.currentUser?.id;
    if (userId == null) throw Exception('User not authenticated');

    final response = await supabase
        .from('user_folders')
        .select()
        .eq('user_id', userId)
        .order('order_index', ascending: true);

    return (response as List)
        .map((json) => LibraryFolder.fromSupabase(json))
        .toList();
  });

  /// Get a single folder by ID
  Future<LibraryFolder?> getFolder(String folderId) => handleApiCall(() async {
    final userId = supabase.auth.currentUser?.id;
    if (userId == null) throw Exception('User not authenticated');

    final response =
        await supabase
            .from('user_folders')
            .select()
            .eq('id', folderId)
            .eq('user_id', userId)
            .maybeSingle();

    return response != null ? LibraryFolder.fromSupabase(response) : null;
  });

  /// Create a new folder
  ///
  /// [nodeType] is `'folder'` (organisation only, never counted against the
  /// owned-database quota) or `'database'`. When omitted the column default
  /// (`'database'`) applies, which is what older callers rely on.
  Future<LibraryFolder> createFolder({
    required String name,
    String? color,
    String? icon,
    int? orderIndex,
    String? parentId,
    String? nodeType,
  }) => handleApiCall(() async {
    final userId = supabase.auth.currentUser?.id;
    if (userId == null) throw Exception('User not authenticated');

    // If no order index provided, get the next available one
    final nextOrder = orderIndex ?? await _getNextFolderOrder();

    final folder = LibraryFolder(
      id: '', // Will be generated by database
      userId: userId,
      name: name,
      color: color ?? '#0FB4E5',
      icon: icon ?? 'folder_container',
      orderIndex: nextOrder,
      parentId: parentId,
      createdAt: DateTime.now(),
      updatedAt: DateTime.now(),
    );

    final response =
        await supabase
            .from('user_folders')
            .insert(<String, dynamic>{
              ...folder.toSupabaseInsert(),
              if (nodeType != null) 'node_type': nodeType,
            })
            .select()
            .single();

    return LibraryFolder.fromSupabase(response);
  });

  /// Ensure the user has the default "My Folder" -> "My Database" structure.
  Future<void> ensureDefaultFolders() async {
    final userId = supabase.auth.currentUser?.id;
    if (userId == null) return;

    // Check if user already has any folders. The Likes collection is created
    // on its own (ensureLikedGamesFolder) and must not count as "has folders",
    // or a user whose first action was a like never gets the default database.
    final existing = await supabase
        .from('user_folders')
        .select('id')
        .eq('user_id', userId)
        .eq('is_liked_games', false)
        .limit(1);

    if ((existing as List).isNotEmpty) return;

    final rootFolder = await createFolder(name: 'My Folder');
    await createFolder(
      name: 'My Database',
      parentId: rootFolder.id,
      icon: 'database',
    );
  }

  /// Update a folder
  Future<LibraryFolder> updateFolder(LibraryFolder folder) =>
      handleApiCall(() async {
        final userId = supabase.auth.currentUser?.id;
        if (userId == null) throw Exception('User not authenticated');

        final current =
            await supabase
                .from('user_folders')
                .select('name')
                .eq('id', folder.id)
                .eq('user_id', userId)
                .maybeSingle();
        final currentName = current?['name'] as String?;
        if (currentName != null &&
            isPermanentLibraryFolderName(currentName) &&
            currentName.trim() != folder.name.trim()) {
          throw StateError('Permanent library folders cannot be renamed.');
        }

        final response =
            await supabase
                .from('user_folders')
                .update({
                  'name': folder.name,
                  'color': folder.color,
                  'icon': folder.icon,
                  'order_index': folder.orderIndex,
                })
                .eq('id', folder.id)
                .eq('user_id', userId)
                .select()
                .single();

        return LibraryFolder.fromSupabase(response);
      });

  /// Delete a folder tree. Every nested folder/database and saved analysis in
  /// that tree is hard-deleted. Confirm with the user before calling.
  Future<void> deleteFolder(String folderId) => handleApiCall(() async {
    final userId = supabase.auth.currentUser?.id;
    if (userId == null) throw Exception('User not authenticated');

    final rows = await _getOwnedFolderRows(userId);
    final folderIds = libraryFolderTreeIds(folderId, rows);
    if (folderIds.isEmpty) return;

    final current = rows.firstWhere(
      (row) => row['id']?.toString() == folderIds.first,
      orElse: () => const <String, Object?>{},
    );
    final currentName = current['name']?.toString();
    if (currentName != null && isPermanentLibraryFolderName(currentName)) {
      throw StateError('Permanent library folders cannot be deleted.');
    }

    await supabase
        .from('user_saved_analyses')
        .delete()
        .eq('user_id', userId)
        .inFilter('folder_id', folderIds);

    for (final id in folderIds.reversed) {
      await supabase
          .from('user_folders')
          .delete()
          .eq('id', id)
          .eq('user_id', userId);
    }
  });

  Future<List<Map<String, Object?>>> _getOwnedFolderRows(String userId) async {
    final response = await supabase
        .from('user_folders')
        .select('id,parent_id,name')
        .eq('user_id', userId);
    return _libraryFolderRowsFromResponse(response);
  }

  /// Get the next available order index for folders
  Future<int> _getNextFolderOrder() async {
    final userId = supabase.auth.currentUser?.id;
    if (userId == null) return 0;

    final response =
        await supabase
            .from('user_folders')
            .select('order_index')
            .eq('user_id', userId)
            .order('order_index', ascending: false)
            .limit(1)
            .maybeSingle();

    if (response == null) return 0;
    return (response['order_index'] as int) + 1;
  }

  // ============ SHARING METHODS ============

  static final _random = Random.secure();
  static const _tokenChars =
      'abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789';

  static String _generateToken([int length = 10]) {
    return List.generate(
      length,
      (_) => _tokenChars[_random.nextInt(_tokenChars.length)],
    ).join();
  }

  /// Generate a share token for a folder and store the owner's display name.
  /// Returns the updated folder with the new share_token.
  Future<LibraryFolder> generateShareToken(String folderId) => handleApiCall(
    () async {
      final user = supabase.auth.currentUser;
      if (user == null) throw Exception('User not authenticated');

      final displayName =
          user.userMetadata?['full_name'] as String? ??
          user.userMetadata?['name'] as String? ??
          user.email?.split('@').first ??
          'Unknown';

      final token = _generateToken();

      final response =
          await supabase
              .from('user_folders')
              .update({'share_token': token, 'owner_display_name': displayName})
              .eq('id', folderId)
              .eq('user_id', user.id)
              .select()
              .single();

      return LibraryFolder.fromSupabase(response);
    },
  );

  /// Revoke sharing for a folder by clearing its share_token.
  Future<void> revokeShareToken(String folderId) => handleApiCall(() async {
    final userId = supabase.auth.currentUser?.id;
    if (userId == null) throw Exception('User not authenticated');

    await supabase
        .from('user_folders')
        .update({'share_token': null})
        .eq('id', folderId)
        .eq('user_id', userId);
  });

  /// Fetch a shared book preview by token (works with anon key for web).
  Future<SharedBookPreview?> getBookByShareToken(String token) =>
      handleApiCall(() async {
        final response = await supabase.rpc(
          'get_shared_book',
          params: {'p_token': token},
        );

        if (response == null) return null;
        return SharedBookPreview.fromJson(response as Map<String, dynamic>);
      });

  /// Subscribe the current user to a shared folder.
  Future<void> subscribeToBook(String folderId) => handleApiCall(() async {
    final userId = supabase.auth.currentUser?.id;
    if (userId == null) throw Exception('User not authenticated');

    await supabase.from('book_subscriptions').insert({
      'folder_id': folderId,
      'subscriber_id': userId,
    });
  });

  /// Unsubscribe the current user from a shared folder.
  Future<void> unsubscribeFromBook(String folderId) => handleApiCall(() async {
    final userId = supabase.auth.currentUser?.id;
    if (userId == null) throw Exception('User not authenticated');

    await supabase
        .from('book_subscriptions')
        .delete()
        .eq('folder_id', folderId)
        .eq('subscriber_id', userId);
  });

  /// Get all folders the current user is subscribed to.
  Future<List<LibraryFolder>> getSubscribedBooks() => handleApiCall(() async {
    final userId = supabase.auth.currentUser?.id;
    if (userId == null) throw Exception('User not authenticated');

    // Fetch subscription folder IDs
    final subs = await supabase
        .from('book_subscriptions')
        .select('folder_id')
        .eq('subscriber_id', userId);

    final folderIds =
        (subs as List).map((s) => s['folder_id'] as String).toList();
    if (folderIds.isEmpty) return [];

    // Fetch the actual folders (RLS grants access via subscription)
    final folders = await supabase
        .from('user_folders')
        .select()
        .inFilter('id', folderIds)
        .order('name', ascending: true);

    return (folders as List)
        .map(
          (json) =>
              LibraryFolder.fromSupabase(json).copyWith(isSubscribed: true),
        )
        .toList();
  });

  /// Check if the current user is subscribed to a folder.
  Future<bool> isSubscribedToBook(String folderId) => handleApiCall(() async {
    final userId = supabase.auth.currentUser?.id;
    if (userId == null) return false;

    final response =
        await supabase
            .from('book_subscriptions')
            .select()
            .eq('folder_id', folderId)
            .eq('subscriber_id', userId)
            .maybeSingle();

    return response != null;
  });

  /// Stream analyses in a subscribed (shared) folder.
  /// Uses a polling-based approach since Supabase realtime streams
  /// filter by the authenticated user's rows (won't work for shared folders).
  Stream<List<SavedAnalysis>> subscribeSharedFolderAnalyses(
    String folderId,
  ) async* {
    // Fetch immediately, then poll every 10 seconds.
    while (true) {
      final response = await supabase
          .from('user_saved_analyses')
          .select()
          .eq('folder_id', folderId)
          .order('created_at', ascending: false);

      yield (response as List)
          .map((json) => SavedAnalysis.fromSupabase(json))
          .toList();

      await Future.delayed(const Duration(seconds: 10));
    }
  }

  // ============ SAVED ANALYSIS METHODS ============

  /// Get all saved analyses for a folder (or all if folderId is null)
  Future<List<SavedAnalysis>> getSavedAnalyses({
    String? folderId,
    bool? isFavorite,
  }) => handleApiCall(() async {
    final userId = supabase.auth.currentUser?.id;
    if (userId == null) throw Exception('User not authenticated');

    const pageSize = 1000;
    final analyses = <SavedAnalysis>[];
    for (var start = 0; ; start += pageSize) {
      var query = supabase
          .from('user_saved_analyses')
          .select()
          .eq('user_id', userId);
      if (folderId != null) query = query.eq('folder_id', folderId);
      if (isFavorite != null) query = query.eq('is_favorite', isFavorite);

      final rows = await query
          .order('created_at', ascending: false)
          .order('id', ascending: false)
          .range(start, start + pageSize - 1);
      analyses.addAll(rows.map(SavedAnalysis.fromSupabase));
      if (rows.length < pageSize) return analyses;
    }
  });

  /// The games of a folder that carry one of [titles] (`White vs Black`).
  /// Finds the candidates for a repeat without reading the whole folder.
  Future<List<ChessGame>> getSavedGamesTitled({
    required String folderId,
    required Set<String> titles,
  }) => handleApiCall(() async {
    final userId = supabase.auth.currentUser?.id;
    if (userId == null) throw Exception('User not authenticated');

    Future<List<Map<String, dynamic>>> read(
      String columns, {
      String? title,
      List<String>? ids,
    }) async {
      const pageSize = 1000;
      final rows = <Map<String, dynamic>>[];
      for (var start = 0; ; start += pageSize) {
        var query = supabase
            .from('user_saved_analyses')
            .select(columns)
            .eq('user_id', userId)
            .eq('folder_id', folderId);
        if (title != null) query = query.eq('title', title);
        if (ids != null) query = query.inFilter('id', ids);
        final page = await query.order('id').range(start, start + pageSize - 1);
        rows.addAll(page);
        if (page.length < pageSize) return rows;
      }
    }

    final List<Map<String, dynamic>> rows;
    if (titles.length <= 5) {
      rows = [
        for (final found in await Future.wait([
          for (final title in titles) read('chess_game', title: title),
        ]))
          ...found,
      ];
    } else {
      // A large paste has thousands of titles, too many for a request.
      final ids = [
        for (final row in await read('id, title'))
          if (titles.contains(row['title'])) row['id'] as String,
      ];
      const chunkSize = 100;
      rows = [
        for (var i = 0; i < ids.length; i += chunkSize)
          ...await read(
            'chess_game',
            ids: ids.sublist(i, (i + chunkSize).clamp(0, ids.length)),
          ),
      ];
    }
    return [
      for (final row in rows)
        ChessGame.fromJson(Map<String, dynamic>.from(row['chess_game'] as Map)),
    ];
  });

  /// Get a single saved analysis by ID
  Future<SavedAnalysis?> getSavedAnalysis(String analysisId) =>
      handleApiCall(() async {
        final userId = supabase.auth.currentUser?.id;
        if (userId == null) throw Exception('User not authenticated');

        final response =
            await supabase
                .from('user_saved_analyses')
                .select()
                .eq('id', analysisId)
                .eq('user_id', userId)
                .maybeSingle();

        return response != null ? SavedAnalysis.fromSupabase(response) : null;
      });

  /// Get the most recently updated saved analysis for a source game.
  ///
  /// This is used when opening a game from database/gamebase lists so the app
  /// can resume and overwrite the existing user analysis instead of creating a
  /// disconnected copy each time.
  Future<SavedAnalysis?> getLatestSavedAnalysisBySourceGame({
    required String sourceGameId,
    String? sourceTournamentId,
  }) => handleApiCall(() async {
    final userId = supabase.auth.currentUser?.id;
    if (userId == null) return null;

    Future<List<dynamic>> fetch({String? tournamentId}) async {
      var query = supabase
          .from('user_saved_analyses')
          .select()
          .eq('user_id', userId)
          .eq('source_game_id', sourceGameId);

      if (tournamentId != null && tournamentId.isNotEmpty) {
        query = query.eq('source_tournament_id', tournamentId);
      }

      return await query
          .order('updated_at', ascending: false)
          .order('created_at', ascending: false)
          .limit(1);
    }

    var response = await fetch(tournamentId: sourceTournamentId);

    // Tournament IDs can differ between data sources for the same game.
    // Fall back to source_game_id-only lookup when strict match finds nothing.
    if (response.isEmpty &&
        sourceTournamentId != null &&
        sourceTournamentId.isNotEmpty) {
      response = await fetch();
    }

    if (response.isEmpty) {
      return null;
    }

    return SavedAnalysis.fromSupabase(response.first);
  });

  /// Create a new saved analysis
  ///
  /// [savedAt] puts a removed game back in its old place; without it the
  /// server's clock files the game as the newest.
  Future<SavedAnalysis> createSavedAnalysis(
    SavedAnalysis analysis, {
    DateTime? savedAt,
  }) => handleApiCall(() async {
    final userId = supabase.auth.currentUser?.id;
    if (userId == null) throw Exception('User not authenticated');

    final response =
        await supabase
            .from('user_saved_analyses')
            .insert({
              ...analysis.toSupabaseInsert(),
              if (savedAt != null)
                'created_at': savedAt.toUtc().toIso8601String(),
            })
            .select()
            .single();

    return SavedAnalysis.fromSupabase(response);
  });

  /// Creates a like or returns the existing saved analysis for this source.
  Future<SavedAnalysis> createGameLike(SavedAnalysis analysis) =>
      handleApiCall(() async {
        if (supabase.auth.currentUser?.id != analysis.userId) {
          throw StateError('My Likes account changed');
        }
        try {
          final result = await supabase.rpc(
            'write_game_like',
            params: {
              'p_source_game_id': analysis.sourceGameId,
              'p_folder_id': analysis.folderId,
              'p_like': analysis.toSupabaseInsert(),
            },
          );
          return SavedAnalysis.fromSupabase(result as Map<String, dynamic>);
        } on PostgrestException catch (error) {
          if (error.code != 'PGRST202') rethrow;
          // The previous schema remains usable during a staggered rollout.
          final existing =
              await supabase
                  .from('user_saved_analyses')
                  .select()
                  .eq('user_id', analysis.userId)
                  .eq('folder_id', analysis.folderId!)
                  .eq('source_game_id', analysis.sourceGameId!)
                  .order('created_at', ascending: false)
                  .limit(1)
                  .maybeSingle();
          if (existing != null) return SavedAnalysis.fromSupabase(existing);
          return createSavedAnalysis(analysis);
        }
      });

  /// Unlikes the source game without touching any copies saved in databases.
  Future<void> deleteGameLike(SavedAnalysis analysis) =>
      handleApiCall(() async {
        if (supabase.auth.currentUser?.id != analysis.userId) {
          throw StateError('My Likes account changed');
        }
        try {
          await supabase.rpc(
            'write_game_like',
            params: {
              'p_source_game_id': analysis.sourceGameId,
              'p_folder_id': analysis.folderId,
            },
          );
        } on PostgrestException catch (error) {
          if (error.code != 'PGRST202') rethrow;
          await supabase
              .from('user_saved_analyses')
              .delete()
              .eq('user_id', analysis.userId)
              .eq('folder_id', analysis.folderId!)
              .eq('source_game_id', analysis.sourceGameId!);
        }
      });

  /// Starts the order of games filed together; see [SavedGameFileOrder].
  Future<SavedGameFileOrder> startFileOrder() => handleApiCall(() async {
    final userId = supabase.auth.currentUser?.id;
    if (userId == null) throw Exception('User not authenticated');

    final newest =
        await supabase
            .from('user_saved_analyses')
            .select('created_at')
            .eq('user_id', userId)
            .order('created_at', ascending: false)
            .limit(1)
            .maybeSingle();
    final session = supabase.auth.currentSession;
    final expiresAt = session?.expiresAt;
    final lifetime = session?.expiresIn;
    DateTime at(int seconds) =>
        DateTime.fromMillisecondsSinceEpoch(seconds * 1000, isUtc: true);
    return SavedGameFileOrder(
      savedGameFileStart(
        deviceNow: DateTime.now(),
        sessionIssuedAt:
            expiresAt == null || lifetime == null
                ? null
                : at(expiresAt - lifetime),
        sessionExpiresAt: expiresAt == null ? null : at(expiresAt),
        newestSaved: DateTime.tryParse(newest?['created_at'] as String? ?? ''),
      ),
    );
  });

  /// Insert many saved analyses in a single request for better performance.
  ///
  /// Each keeps its own `createdAt` from [startFileOrder]. It is sent as the
  /// change time too, because installed desktop versions list by that one.
  Future<void> createSavedAnalysesBulk(List<SavedAnalysis> analyses) =>
      handleApiCall(() async {
        if (analyses.isEmpty) return;
        final userId = supabase.auth.currentUser?.id;
        if (userId == null) throw Exception('User not authenticated');

        // Supabase handles a list payload as a single bulk insert.
        final rows = [
          for (final analysis in analyses)
            {
              ...analysis.toSupabaseInsert(),
              'created_at': analysis.createdAt.toUtc().toIso8601String(),
              'updated_at': analysis.createdAt.toUtc().toIso8601String(),
            },
        ];
        await supabase.from('user_saved_analyses').insert(rows);
      });

  /// Returns the subset of [sourceGameIds] already present in a folder.
  Future<Set<String>> getExistingSourceGameIdsInFolder({
    required String folderId,
    required List<String> sourceGameIds,
  }) => handleApiCall(() async {
    if (sourceGameIds.isEmpty) return <String>{};
    final userId = supabase.auth.currentUser?.id;
    if (userId == null) throw Exception('User not authenticated');

    // Keep chunk size moderate to avoid very large `IN (...)` payloads.
    const chunkSize = 250;
    final existing = <String>{};

    for (var i = 0; i < sourceGameIds.length; i += chunkSize) {
      final end = (i + chunkSize).clamp(0, sourceGameIds.length);
      final chunk = sourceGameIds.sublist(i, end);
      final response = await supabase
          .from('user_saved_analyses')
          .select('source_game_id')
          .eq('user_id', userId)
          .eq('folder_id', folderId)
          .inFilter('source_game_id', chunk);

      for (final row in (response as List)) {
        final id = row['source_game_id']?.toString();
        if (id != null && id.isNotEmpty) existing.add(id);
      }
    }

    return existing;
  });

  /// Update a saved analysis
  Future<SavedAnalysis> updateSavedAnalysis(SavedAnalysis analysis) =>
      handleApiCall(() async {
        final userId = supabase.auth.currentUser?.id;
        if (userId == null) throw Exception('User not authenticated');

        final response =
            await supabase
                .from('user_saved_analyses')
                .update({
                  'title': analysis.title,
                  'folder_id': analysis.folderId,
                  // Same cloud-safety rule as the insert payload: an
                  // impossible calendar date must never reach the server.
                  'chess_game': cloudSafeChessGameJson(analysis.chessGame),
                  'analysis_state': analysis.analysisState,
                  'variation_comments': analysis.variationComments,
                  'move_nags': analysis.moveNags,
                  'last_viewed_position': analysis.lastViewedPosition,
                  'tags': analysis.tags,
                  'notes': analysis.notes,
                  'is_favorite': analysis.isFavorite,
                  'updated_at': DateTime.now().toUtc().toIso8601String(),
                })
                .eq('id', analysis.id)
                .eq('user_id', userId)
                .select()
                .single();

        return SavedAnalysis.fromSupabase(response);
      });

  /// Writes a saved game's [title] and PGN tags. Its moves, notes and
  /// everything else a client stored with it stay as the server has them.
  Future<void> updateSavedGameDetails({
    required String analysisId,
    required String title,
    required ChessGame game,
  }) => handleApiCall(() async {
    final userId = supabase.auth.currentUser?.id;
    if (userId == null) throw Exception('User not authenticated');

    final row =
        await supabase
            .from('user_saved_analyses')
            .select('chess_game')
            .eq('id', analysisId)
            .eq('user_id', userId)
            .maybeSingle();
    if (row == null) throw Exception('This game is no longer in your library.');
    await supabase
        .from('user_saved_analyses')
        .update({
          'title': title,
          'chess_game': {
            ...row['chess_game'] as Map<String, dynamic>,
            'md': cloudSafeChessGameJson(game)['md'],
          },
          'updated_at': DateTime.now().toUtc().toIso8601String(),
        })
        .eq('id', analysisId)
        .eq('user_id', userId);
  });

  /// Update last opened timestamp
  Future<void> updateLastOpened(String analysisId) => handleApiCall(() async {
    final userId = supabase.auth.currentUser?.id;
    if (userId == null) throw Exception('User not authenticated');

    await supabase
        .from('user_saved_analyses')
        .update({'last_opened_at': DateTime.now().toUtc().toIso8601String()})
        .eq('id', analysisId)
        .eq('user_id', userId);
  });

  /// Delete a saved analysis
  Future<void> deleteSavedAnalysis(String analysisId, {String? folderId}) =>
      handleApiCall(() async {
        final userId = supabase.auth.currentUser?.id;
        if (userId == null) throw Exception('User not authenticated');

        var query = supabase
            .from('user_saved_analyses')
            .delete()
            .eq('id', analysisId)
            .eq('user_id', userId);
        if (folderId != null) query = query.eq('folder_id', folderId);
        await query;
      });

  /// Move analysis to a different folder. `folderId` is required — the DB
  /// rejects NULL on user_saved_analyses.folder_id. Previously this accepted
  /// nullable folderId; callers used `null` to "remove from folder" which
  /// silently orphaned rows and made them count toward the free save cap
  /// while being invisible in the UI.
  Future<void> moveAnalysisToFolder(String analysisId, String folderId) =>
      handleApiCall(() async {
        final userId = supabase.auth.currentUser?.id;
        if (userId == null) throw Exception('User not authenticated');

        await supabase
            .from('user_saved_analyses')
            .update({'folder_id': folderId})
            .eq('id', analysisId)
            .eq('user_id', userId);
      });

  /// Toggle favorite status
  Future<void> toggleFavorite(String analysisId, bool isFavorite) =>
      handleApiCall(() async {
        final userId = supabase.auth.currentUser?.id;
        if (userId == null) throw Exception('User not authenticated');

        await supabase
            .from('user_saved_analyses')
            .update({'is_favorite': isFavorite})
            .eq('id', analysisId)
            .eq('user_id', userId);
      });

  /// Total number of analyses the current user owns across every folder.
  /// Fresh, server-side count — do not derive this from the realtime stream
  /// provider, which can return a stale cached value right after a save and
  /// let the user squeak past the free-tier cap.
  Future<int> getTotalAnalysisCountForCurrentUser() => handleApiCall(() async {
    final userId = supabase.auth.currentUser?.id;
    if (userId == null) throw Exception('User not authenticated');

    return supabase
        .from('user_saved_analyses')
        .count(CountOption.exact)
        .eq('user_id', userId);
  });

  /// Count of analyses saved **directly** in [folderId], not counting
  /// sub-folders. Used by the tree PGN export so every folder level gets
  /// its own file and the progress total matches the streamed game count.
  Future<int> getDirectAnalysisCountInFolder(String folderId) =>
      handleApiCall(() async {
        final count = await supabase
            .from('user_saved_analyses')
            .count(CountOption.exact)
            .eq('folder_id', folderId);
        return count;
      });

  /// Get count of analyses in a folder (including sub-folders)
  Future<int> getAnalysisCountInFolder(String folderId) =>
      handleApiCall(() async {
        final folderIds = await _getVisibleFolderTreeIds(folderId);

        // Do not filter by user_id here; RLS lets subscribed users count shared
        // folders they can read.
        final count = await supabase
            .from('user_saved_analyses')
            .count(CountOption.exact)
            .inFilter('folder_id', folderIds);

        return count;
      });

  // ============ PAGINATED QUERIES ============
  //
  // No `id` after `created_at`: a file's games never tie (SavedGameFileOrder),
  // and the index ends at created_at, so the database would sort a whole
  // folder for every page.

  /// Paginated query for folder contents (owned folders).
  /// Uses the composite index (user_id, folder_id, created_at DESC).
  Future<List<SavedAnalysis>> getSavedAnalysesPaginated({
    required String folderId,
    int limit = 30,
    int offset = 0,
  }) => handleApiCall(() async {
    final userId = supabase.auth.currentUser?.id;
    if (userId == null) throw Exception('User not authenticated');

    final response = await supabase
        .from('user_saved_analyses')
        .select()
        .eq('user_id', userId)
        .eq('folder_id', folderId)
        .order('created_at', ascending: false)
        .range(offset, offset + limit - 1);

    return (response as List)
        .map((json) => SavedAnalysis.fromSupabase(json))
        .toList();
  });

  /// Paginated query for shared folder contents (RLS handles access control).
  Future<List<SavedAnalysis>> getSharedFolderAnalysesPaginated({
    required String folderId,
    int limit = 30,
    int offset = 0,
  }) => handleApiCall(() async {
    final response = await supabase
        .from('user_saved_analyses')
        .select()
        .eq('folder_id', folderId)
        .order('created_at', ascending: false)
        .range(offset, offset + limit - 1);

    return (response as List)
        .map((json) => SavedAnalysis.fromSupabase(json))
        .toList();
  });

  /// Count analyses in a shared folder (including sub-folders).
  Future<int> getSharedFolderAnalysisCount(String folderId) =>
      handleApiCall(() async {
        final folderIds = await _getVisibleFolderTreeIds(folderId);

        final response =
            await supabase
                .from('user_saved_analyses')
                .select('id')
                .inFilter('folder_id', folderIds)
                .count();

        return response.count;
      });

  Future<List<String>> _getVisibleFolderTreeIds(String rootFolderId) async {
    final root = rootFolderId.trim();
    if (root.isEmpty) return const <String>[];

    final folderIds = <String>[root];
    final seen = <String>{root};
    var queue = <String>[root];

    while (queue.isNotEmpty) {
      final response = await supabase
          .from('user_folders')
          .select('id')
          .inFilter('parent_id', queue);
      final nextQueue = <String>[];
      for (final row in _libraryFolderRowsFromResponse(response)) {
        final id = row['id']?.toString();
        if (id == null || id.isEmpty || !seen.add(id)) continue;
        folderIds.add(id);
        nextQueue.add(id);
      }
      queue = nextQueue;
    }

    return folderIds;
  }

  // ============ STREAM SUBSCRIPTIONS ============

  /// Stream folder changes for real-time updates
  Stream<List<LibraryFolder>> subscribeFolders() {
    final userId = supabase.auth.currentUser?.id;
    if (userId == null) {
      return Stream.error(Exception('User not authenticated'));
    }

    return supabase
        .from('user_folders')
        .stream(primaryKey: ['id'])
        .eq('user_id', userId)
        .order('order_index')
        .map(
          (data) =>
              data.map((json) => LibraryFolder.fromSupabase(json)).toList(),
        );
  }

  /// Stream analyses in a folder for real-time updates
  Stream<List<SavedAnalysis>> subscribeAnalyses({String? folderId}) {
    final userId = supabase.auth.currentUser?.id;
    if (userId == null) {
      return Stream.error(Exception('User not authenticated'));
    }

    final streamBuilder = supabase
        .from('user_saved_analyses')
        .stream(primaryKey: ['id'])
        .eq('user_id', userId);

    // Filter in memory since stream doesn't support conditional eq()
    return streamBuilder.order('created_at', ascending: false).map((data) {
      final analyses =
          data.map((json) => SavedAnalysis.fromSupabase(json)).toList();

      if (folderId != null) {
        return analyses.where((a) => a.folderId == folderId).toList();
      }
      return analyses;
    });
  }

  // ============ LIKES COLLECTION ============

  /// Returns the user's Likes collection, creating it on first access.
  ///
  /// Identified ONLY by `is_liked_games = true` (a partial unique index per
  /// user), never by its display name. Mechanically it is an ordinary folder
  /// of `user_saved_analyses` rows; policy-wise it is exempt from the
  /// saved-game and database quotas and governed by the seven-day window.
  Future<LibraryFolder> ensureLikedGamesFolder() => handleApiCall(() async {
    final userId = supabase.auth.currentUser?.id;
    if (userId == null) throw Exception('User not authenticated');

    Future<Map<String, dynamic>?> selectExisting() => supabase
        .from('user_folders')
        .select()
        .eq('user_id', userId)
        .eq('is_liked_games', true)
        .maybeSingle();

    final existing = await selectExisting();
    if (existing != null) return LibraryFolder.fromSupabase(existing);

    final nextOrder = await _getNextFolderOrder();
    try {
      final response =
          await supabase
              .from('user_folders')
              .insert({
                'user_id': userId,
                'name': 'My Likes',
                'color': '#F5453A',
                'icon': 'liked',
                'order_index': nextOrder,
                'is_liked_games': true,
              })
              .select()
              .single();
      return LibraryFolder.fromSupabase(response);
    } on PostgrestException catch (e) {
      // Another device or window created it between the select and the
      // insert; the unique index rejected ours. Use theirs.
      if (e.code != '23505') rethrow;
      final raced = await selectExisting();
      if (raced == null) rethrow;
      return LibraryFolder.fromSupabase(raced);
    }
  });

  /// Update only the classification tags of a saved analysis.
  ///
  /// Tag taps must not write a stale chess tree, comments or folder back over
  /// the row, so this patches the smallest server surface the tag picker needs.
  Future<SavedAnalysis> updateSavedAnalysisTags({
    required String analysisId,
    required List<String> tags,
  }) => handleApiCall(() async {
    final userId = supabase.auth.currentUser?.id;
    if (userId == null) throw Exception('User not authenticated');

    final response =
        await supabase
            .from('user_saved_analyses')
            .update({
              'tags': tags,
              'updated_at': DateTime.now().toUtc().toIso8601String(),
            })
            .eq('id', analysisId)
            .eq('user_id', userId)
            .select()
            .single();

    return SavedAnalysis.fromSupabase(response);
  });

  /// My Likes read query. Search, tags, structured filters and the sort all
  /// run in PostgREST against the whole Likes collection, so changing any of
  /// them re-runs this query instead of re-sorting rows already on screen.
  Future<List<SavedAnalysis>> getLikedAnalysesForView({
    required String folderId,
    LikedAnalysesQuery query = const LikedAnalysesQuery(),
  }) => handleApiCall(() async {
    final userId = supabase.auth.currentUser?.id;
    if (userId == null) throw Exception('User not authenticated');

    var filtered = supabase
        .from('user_saved_analyses')
        .select()
        .eq('user_id', userId)
        .eq('folder_id', folderId);

    final tags = <String>{
      for (final tag in query.tags)
        if (tag.trim().isNotEmpty) tag.trim(),
    }.toList();
    if (tags.isNotEmpty) {
      // `tags && ARRAY[...]`: a like matches when it carries ANY selected tag.
      filtered = filtered.overlaps('tags', tags);
    }

    final term = query.search.replaceAll(RegExp(r'[(),%]'), ' ').trim();
    if (term.isNotEmpty) {
      // `event` can still hold a Lichess pairing label on rows the server has
      // not repaired yet; the tournament is in the snapshot's BroadcastName
      // (Trello #1540).
      filtered = filtered.or(
        'title.ilike.%$term%,white_name.ilike.%$term%,'
        'black_name.ilike.%$term%,event.ilike.%$term%,'
        'chess_game->md->>BroadcastName.ilike.%$term%',
      );
    }

    final resultCode = switch (query.result) {
      LikedGamesResultFilter.any => null,
      LikedGamesResultFilter.whiteWins => 'W',
      LikedGamesResultFilter.blackWins => 'B',
      LikedGamesResultFilter.draw => 'D',
    };
    if (resultCode != null) filtered = filtered.eq('result', resultCode);

    final speed = switch (query.timeControl) {
      LikedGamesTimeControlFilter.any => null,
      LikedGamesTimeControlFilter.classical => 'classical',
      LikedGamesTimeControlFilter.rapid => 'rapid',
      LikedGamesTimeControlFilter.blitz => 'blitz',
    };
    if (speed != null) {
      // Games whose speed could not be classified are never excluded.
      filtered = filtered.or('time_control.is.null,time_control.eq.$speed');
    }

    final PostgrestTransformBuilder<PostgrestList> ordered = switch (query
        .sort) {
      LikedGamesSort.likedNewest => filtered.order(
        'created_at',
        ascending: false,
      ),
      LikedGamesSort.likedOldest => filtered.order(
        'created_at',
        ascending: true,
      ),
      LikedGamesSort.gameDateNewest => filtered
          .order('game_date', ascending: false, nullsFirst: false)
          .order('created_at', ascending: false),
      LikedGamesSort.ratingHighest => filtered
          .order('avg_elo', ascending: false, nullsFirst: false)
          .order('created_at', ascending: false),
      LikedGamesSort.whitePlayer => filtered
          .order('white_name', ascending: true, nullsFirst: false)
          .order('created_at', ascending: false),
    };

    final response = await ordered;
    return (response as List)
        .map((json) => SavedAnalysis.fromSupabase(json))
        .toList();
  });
}
