import 'package:hooks_riverpod/hooks_riverpod.dart';

import 'package:chessever/desktop/models/player_source_preview.dart';
import 'package:chessever/repository/gamebase/gamebase_repository.dart';
import 'package:chessever/repository/sqlite/app_database.dart';

/// How long a ChessEver preview is reused before it is asked again.
const Duration kChessEverPreviewMaxAge = Duration(hours: 12);

/// What the ChessEver database holds for a Gamebase player before a
/// download: `GET /api/player/{id}/download-preview` (Gamebase 1.36.0,
/// cached 1 h there), or the unfiltered `/stats` while the server lacks it,
/// kept here in `AppDatabase` for 12 hours so a profile opens with its
/// numbers. Null when the server has nothing.
final chessEverSourcePreviewProvider =
    FutureProvider.family<PlayerSourcePreview?, String>((ref, playerId) async {
      final id = playerId.trim();
      if (id.isEmpty) return null;
      final key = 'desktop_source_preview_v2:chessever:$id';
      final database = AppDatabase.instance;
      final now = DateTime.now().millisecondsSinceEpoch;
      try {
        final cached = await database.getJson<Object?>(key);
        if (cached is Map) {
          final at = cached['atMs'];
          if (at is num &&
              now - at.toInt() < kChessEverPreviewMaxAge.inMilliseconds) {
            return cached['kind'] == 'download-preview'
                ? playerSourcePreviewFromGamebaseDownloadPreview(cached['body'])
                : playerSourcePreviewFromGamebaseStats(cached['body']);
          }
        }
      } catch (_) {}
      final repository = ref.read(gamebaseRepositoryProvider);
      // The download preview (Gamebase 1.36.0) when the server has it; the
      // unfiltered stats until then, or while it is busy.
      Map<String, dynamic>? preview;
      try {
        preview = await repository.getPlayerDownloadPreview(playerId: id);
      } catch (_) {
        preview = null;
      }
      final body = preview ?? await repository.getPlayerStats(playerId: id);
      try {
        await database.setJson(key, <String, Object?>{
          'atMs': now,
          'kind': preview != null ? 'download-preview' : 'stats',
          'body': body,
        });
      } catch (_) {}
      return preview != null
          ? playerSourcePreviewFromGamebaseDownloadPreview(body)
          : playerSourcePreviewFromGamebaseStats(body);
    });
