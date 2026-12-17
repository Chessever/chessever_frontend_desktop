import 'package:chessever/desktop/services/desktop_supabase_init.dart';
import 'package:chessever/providers/auth_state_provider.dart';
import 'package:chessever/repository/liked_games/like_realtime.dart';
import 'package:chessever/repository/liked_games/liked_games_provider.dart';
import 'package:flutter/foundation.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

/// The client that reads a game's like count. A game's count is public
/// (`game_like_summary` answers signed-out callers too), so a guest reads it
/// like everyone else; only liking needs an account. Watching the user
/// re-reads the count, and this account's heart, when the account changes.
final _likeClientProvider = Provider<SupabaseClient?>((ref) {
  ref.watch(currentUserProvider.select((user) => user?.id));
  if (!DesktopSupabaseInit.isInitialized) return null;
  return Supabase.instance.client;
});

final _likeChangesProvider = StreamProvider.autoDispose.family<int, String>((
  ref,
  likeId,
) {
  final client = ref.watch(_likeClientProvider);
  if (client == null || likeId.isEmpty) return const Stream.empty();
  return gameLikeChanges(client, likeId);
});

/// The server's like count for a game and whether this account is one of
/// them (`liked` is null when the server did not say, and false for a guest).
typedef DesktopGameLikeSummary = ({int count, bool? liked});

/// The server's answer for one game, re-read on every like change.
final desktopGameLikeSummaryProvider = FutureProvider.autoDispose.family<
  DesktopGameLikeSummary?,
  String
>((ref, likeId) async {
  ref.watch(_likeChangesProvider(likeId).select((value) => value.valueOrNull));
  final client = ref.watch(_likeClientProvider);
  if (client == null || likeId.isEmpty) return null;
  try {
    Object? raw;
    try {
      raw = await client.rpc(
        'game_like_summary',
        params: {'p_source_game_id': likeId},
      );
    } on PostgrestException catch (error) {
      if (error.code != 'PGRST202') rethrow;
      // Keep the old count during a staggered rollout.
      final count = parseDesktopGameLikeCount(
        await client.rpc(
          'game_like_count',
          params: {'p_source_game_id': likeId},
        ),
      );
      return count == null ? null : (count: count, liked: null);
    }
    if (raw is! Map || raw['liked'] is! bool) return null;
    final count = parseDesktopGameLikeCount(raw['count']);
    return count == null ? null : (count: count, liked: raw['liked'] as bool);
  } catch (error) {
    debugPrint('[LikeCount] $likeId failed: $error');
    return null;
  }
});

/// The server's count of other accounts plus this account's local heart.
/// Shown to guests too: they see how many people liked a game, and are asked
/// to sign in only when they press the heart.
final desktopGameLikeCountProvider = FutureProvider.autoDispose
    .family<int?, String>((ref, likeId) async {
      final id = likeId.trim();
      if (id.isEmpty) return null;
      final pending = ref.watch(isGameLikePendingProvider(id));
      final local = ref.watch(
        likedGamesProvider.select(
          (value) => value.valueOrNull?.any((row) => row.sourceGameId == id),
        ),
      );
      final summary = ref.watch(desktopGameLikeSummaryProvider(id));
      final snapshot =
          summary.hasValue
              ? summary.valueOrNull
              : await ref.watch(desktopGameLikeSummaryProvider(id).future);
      if (snapshot == null) return null;
      final serverLiked = snapshot.liked;
      if (serverLiked == null || (local == null && !pending)) {
        return snapshot.count;
      }
      final others = snapshot.count - (serverLiked ? 1 : 0);
      return others + (pending || local == true ? 1 : 0);
    });

/// The RPC answers a bare bigint, which PostgREST may send as a number or a
/// numeric string.
@visibleForTesting
int? parseDesktopGameLikeCount(Object? raw) {
  final value = switch (raw) {
    int v => v,
    num v when v.isFinite => v.toInt(),
    String v => int.tryParse(v.trim()),
    _ => null,
  };
  return value == null || value < 0 ? null : value;
}
