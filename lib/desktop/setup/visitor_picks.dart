import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';

import 'package:chessever/desktop/auth/web_sign_in_public_data.dart';
import 'package:chessever/desktop/repertoire/my_repertoire_provider.dart';
import 'package:chessever/desktop/repertoire/repertoire_positions_provider.dart';
import 'package:chessever/desktop/repertoire/repertoire_sync.dart';
import 'package:chessever/desktop/services/library_folder_create_guard.dart';
import 'package:chessever/repository/freemium/freemium_quota.dart';
import 'package:chessever/repository/freemium/freemium_quota_repository.dart';
import 'package:chessever/repository/library/library_repository.dart';
import 'package:chessever/repository/library/models/library_folder.dart';
import 'package:chessever/repository/library/models/saved_analysis.dart';
import 'package:chessever/repository/supabase/game/games.dart';
import 'package:chessever/screens/chessboard/analysis/chess_game.dart';
import 'package:chessever/screens/tour_detail/games_tour/models/games_tour_model.dart';
import 'package:chessever/screens/tour_detail/games_tour/utils/live_game_position_resolver.dart';

/// The games a visitor has picked on the Library page. Kept above the page,
/// so another tab does not lose them.
final webVisitorGamesProvider = StateProvider<List<GamesTourModel>>(
  (_) => const [],
);

/// Finished games between the strongest players in the events on now, which
/// a free account may open and save.
final visitorTopGamesProvider =
    FutureProvider.autoDispose<List<GamesTourModel>>((ref) async {
      final link = ref.keepAlive();
      final expiry = Timer(const Duration(minutes: 5), link.close);
      ref.onDispose(expiry.cancel);
      final client = WebSignInPublicDataClient();
      try {
        return visitorTopGames(await client.events());
      } catch (_) {
        // A failure must be retried on the next watch, not cached.
        link.close();
        rethrow;
      } finally {
        client.close();
      }
    });

/// The strongest finished games of the last week in the public events feed.
@visibleForTesting
List<GamesTourModel> visitorTopGames(Map<String, dynamic> feed) {
  final at = DateTime.tryParse('${feed['generatedAt']}');
  final since = at?.subtract(const Duration(days: 7));
  final seen = <String>{};
  final games = <(int, GamesTourModel)>[];
  for (final raw in feed['games'] as List? ?? const []) {
    if (raw is! Map) continue;
    try {
      final game = GamesTourModel.fromGame(
        Games.fromJson(Map<String, dynamic>.from(raw)),
      );
      final played = game.lastMoveTime ?? game.gameDay;
      final white = game.whitePlayer.rating;
      final black = game.blackPlayer.rating;
      if (!game.gameStatus.isFinished ||
          (game.lastMove ?? '').isEmpty ||
          !isValidGameFen(game.fen ?? '') ||
          white <= 0 ||
          black <= 0 ||
          played == null ||
          since != null && played.isBefore(since) ||
          !seen.add(game.gameId)) {
        continue;
      }
      final event = raw['event_name']?.toString().trim() ?? '';
      games.add((
        // A won game says more on a small board than a drawn one.
        white + black + (game.gameStatus == GameStatus.draw ? 0 : 150),
        event.isEmpty ? game : game.copyWith(eventName: event),
      ));
    } catch (error) {
      // A row without two named players cannot be drawn; skip it.
      debugPrint('[VisitorPicks] Skipped a game: $error');
    }
  }
  games.sort((a, b) => b.$1.compareTo(a.$1));
  return [for (final (_, game) in games.take(12)) game];
}

/// Where a visitor's games went. [saved] can be short of what they picked;
/// [full] says it is because the account has no room for more.
typedef VisitorGamesSaved = ({int saved, bool full, LibraryFolder folder});

/// Saves the picked games to the account that has just signed in: into My
/// Database, or the account's first database. The first pick ends up on top.
Future<VisitorGamesSaved> saveVisitorGames(
  LibraryRepository library,
  List<GamesTourModel> games,
  Future<ChessGame> Function(GamesTourModel) resolve,
) async {
  // All of them are read before the first is saved. When none can be, nothing
  // was saved and the caller may try again without saving a game twice.
  final ready = <({GamesTourModel game, ChessGame moves})>[];
  Object? unread;
  for (final game in games) {
    try {
      ready.add((game: game, moves: await resolve(game)));
    } catch (error) {
      unread = error;
    }
  }
  if (ready.isEmpty) throw StateError('No game could be read: $unread');
  final folders = await library.getFolders();
  final folder =
      visitorLibraryDatabase(folders) ??
      await library.createFolder(
        name: 'My Database',
        icon: 'database',
        nodeType: kLibraryNodeTypeDatabase,
      );
  var saved = 0;
  for (final (:game, :moves) in ready.reversed) {
    final now = DateTime.now();
    try {
      await library.createSavedAnalysis(
        SavedAnalysis(
          id: '',
          userId: folder.userId,
          folderId: folder.id,
          title: '${game.whitePlayer.name} vs ${game.blackPlayer.name}',
          chessGame: moves,
          analysisState: const {},
          variationComments: const {},
          lastViewedPosition: -1,
          tags: const [],
          isFavorite: false,
          createdAt: now,
          updatedAt: now,
        ),
      );
    } catch (error) {
      final full =
          freemiumQuotaRejection(
            error,
            fallbackKind: FreemiumQuotaKind.savedGames,
          ) !=
          null;
      if (full || saved > 0) return (saved: saved, full: full, folder: folder);
      rethrow;
    }
    saved++;
  }
  return (saved: saved, full: false, folder: folder);
}

/// The account's own database for loose games.
@visibleForTesting
LibraryFolder? visitorLibraryDatabase(List<LibraryFolder> folders) {
  final databases = [
    for (final folder in folders)
      if (!folder.isLikedGames &&
          !folder.isSubscribed &&
          libraryCloudNodeIsDatabase(folder, folders))
        folder,
  ];
  for (final folder in databases) {
    if (folder.name.trim().toLowerCase() == 'my database') return folder;
  }
  return databases.firstOrNull;
}

/// Moves the openings picked while signed out into [account], and returns how
/// many it had no room for.
///
/// The first sign-in on a device takes them by itself (`repertoire_sync.dart`).
/// An account that has been here before does not look again, so what it lacks
/// is added here, within its limit.
Future<int> keepVisitorOpenings(
  T Function<T>(ProviderListenable<T>) read,
  String account,
) async {
  final picks = read(myRepertoireProvider(null)).openings;
  if (picks.isEmpty) return 0;
  final sync = read(repertoireSyncControllerProvider(account));
  await sync?.sync();
  // Offline: the first sync that works takes them.
  if (sync == null || !sync.adopted) return 0;
  final own = read(myRepertoireProvider(account)).openings;
  final has = {for (final opening in own) opening.id};
  final missing = [
    for (final opening in picks)
      if (!has.contains(opening.id)) opening.selection,
  ];
  var left = 0;
  if (missing.isNotEmpty) {
    final positions = read(repertoirePositionsProvider(account)).length;
    // Only the server knows this early whether the account has Premium.
    final premium =
        own.length + positions + missing.length > freeRepertoireEntries &&
        (await read(
          freemiumQuotaRepositoryProvider,
        ).check(FreemiumQuotaKind.savedGames)).isPremium;
    final edit = await read(
      myRepertoireProvider(account).notifier,
    ).applyEdits(add: missing, premium: premium);
    if (edit.failed) return 0;
    left = edit.limited.length;
  }
  await read(myRepertoireProvider(null).notifier).applyEdits(
    removeIds: {for (final opening in picks) opening.id},
    premium: false,
  );
  return left;
}
