import 'package:hooks_riverpod/hooks_riverpod.dart';

import 'package:chessever/desktop/models/player_source_preview.dart';
import 'package:chessever/repository/gamebase/gamebase_repository.dart';
import 'package:chessever/repository/sqlite/app_database.dart';

/// How long a ChessEver preview is reused before it is asked again.
const Duration kChessEverPreviewMaxAge = Duration(hours: 12);

/// What the ChessEver database holds for a Gamebase player before a
/// download: one `GET /api/player/{id}/stats` (unfiltered, cached 5 min on
/// the server), kept here in memory and in `AppDatabase` for 12 hours so a
/// profile opens with its numbers. Null when the server has nothing.
final chessEverSourcePreviewProvider =
    FutureProvider.family<PlayerSourcePreview?, String>((ref, playerId) async {
      final id = playerId.trim();
      if (id.isEmpty) return null;
      final key = 'desktop_source_preview_v1:chessever:$id';
      final database = AppDatabase.instance;
      final now = DateTime.now().millisecondsSinceEpoch;
      try {
        final cached = await database.getJson<Object?>(key);
        if (cached is Map) {
          final at = cached['atMs'];
          if (at is num &&
              now - at.toInt() < kChessEverPreviewMaxAge.inMilliseconds) {
            return playerSourcePreviewFromGamebaseStats(cached['body']);
          }
        }
      } catch (_) {}
      final body = await ref
          .read(gamebaseRepositoryProvider)
          .getPlayerStats(playerId: id);
      try {
        await database.setJson(key, <String, Object?>{
          'atMs': now,
          'body': body,
        });
      } catch (_) {}
      return playerSourcePreviewFromGamebaseStats(body);
    });
