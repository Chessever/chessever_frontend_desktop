import 'package:chessever/desktop/auth/web_account.dart';
import 'dart:async';
import 'package:chessever/desktop/auth/web_sign_in_public_data.dart';

import 'package:hooks_riverpod/hooks_riverpod.dart';

import 'package:chessever/desktop/services/likes/community_likes_models.dart';
import 'package:chessever/desktop/services/likes/community_likes_repository.dart';

/// What the Likes tab shows: the explanation, the ranked games or the
/// players in them.
enum CommunityLikesSection { about, games, players }

final communityLikesSectionProvider = StateProvider<CommunityLikesSection>(
  (ref) => CommunityLikesSection.games,
);

/// The ranking period the Likes tab shows. Starts on Week, like the phone.
final communityLikesPeriodProvider = StateProvider<CommunityLikesPeriod>(
  (ref) => CommunityLikesPeriod.week,
);

/// A day inside an earlier period the user stepped back to, or null to follow
/// the clock (the current period). Changing period clears it.
final communityLikesDayProvider = StateProvider<DateTime?>((ref) => null);

/// The first of [candidates] whose ranking holds at least one game, or null
/// when none does. Stops at the first ranking that is not live, needs
/// Premium or fails, so the tab shows that state instead of guessing.
Future<CommunityLikesQuery?> firstRankedCommunityLikesQuery(
  Iterable<CommunityLikesQuery> candidates,
  Future<CommunityLikesResult> Function(CommunityLikesQuery query) fetch, {
  bool Function()? canContinue,
}) async {
  for (final query in candidates) {
    if (canContinue != null && !canContinue()) return null;
    final CommunityLikesResult result;
    try {
      result = await fetch(query);
    } catch (_) {
      return null;
    }
    // Cancellation must stop downstream fetches as well as publication.
    if (canContinue != null && !canContinue()) return null;
    if (result.status != CommunityLikesStatus.ranked) return null;
    if (result.entries.isNotEmpty) return query;
  }
  return null;
}

/// The query the Likes tab is reading right now.
CommunityLikesQuery communityLikesActiveQuery(WidgetRef ref, {DateTime? now}) {
  final period = ref.watch(communityLikesPeriodProvider);
  final day = ref.watch(communityLikesDayProvider);
  return CommunityLikesQuery(period, day ?? now ?? DateTime.now());
}

/// First page of a ranking. Kept warm for a few minutes after the tab stops
/// watching it, so flicking between periods does not refetch every time.
final communityLikesProvider = FutureProvider.autoDispose
    .family<CommunityLikesResult, CommunityLikesQuery>((ref, query) async {
      final link = ref.keepAlive();
      final expiry = Timer(const Duration(minutes: 5), link.close);
      ref.onDispose(expiry.cancel);
      try {
        if (ref.watch(webVisitorProvider)) {
          final client = WebSignInPublicDataClient();
          ref.onDispose(client.close);
          return (await client.likes(query)).result;
        }
        return await ref.watch(communityLikesRepositoryProvider).fetch(query);
      } catch (_) {
        // A failure must be retried on the next watch, not cached.
        link.close();
        rethrow;
      }
    });

class CommunityLikesPagingState {
  const CommunityLikesPagingState({
    this.entries = const [],
    this.cursor,
    this.loading = false,
    this.failed = false,
  });

  /// Pages after the first, in rank order.
  final List<CommunityLikesEntry> entries;
  final CommunityLikesCursor? cursor;
  final bool loading;
  final bool failed;

  bool get hasMore => cursor != null;
}

/// Pages after the first, shared by Games and Players for one window.
final communityLikesPagesProvider = StateNotifierProvider.autoDispose.family<
  CommunityLikesPages,
  CommunityLikesPagingState,
  CommunityLikesQuery
>((ref, query) {
  final first = ref.watch(communityLikesProvider(query));
  final initial =
      ref.watch(webVisitorProvider) || first.isLoading || first.hasError
          ? null
          : first.valueOrNull;
  return CommunityLikesPages(
    initial,
    (cursor) =>
        ref.read(communityLikesRepositoryProvider).fetch(query, after: cursor),
  );
});

class CommunityLikesPages extends StateNotifier<CommunityLikesPagingState> {
  CommunityLikesPages(CommunityLikesResult? first, this._fetch)
    : _firstPageGameIds = {
        for (final entry in first?.entries ?? <CommunityLikesEntry>[])
          entry.game.gameId,
      },
      super(CommunityLikesPagingState(cursor: first?.nextCursor));

  final Set<String> _firstPageGameIds;

  final Future<CommunityLikesResult> Function(CommunityLikesCursor cursor)
  _fetch;

  Future<void> loadMore() async {
    final cursor = state.cursor;
    if (cursor == null || state.loading) return;
    final previous = state.entries;
    state = CommunityLikesPagingState(
      entries: previous,
      cursor: cursor,
      loading: true,
    );
    try {
      final page = await _fetch(cursor);
      if (!mounted) return;
      if (page.status != CommunityLikesStatus.ranked) {
        throw StateError('Ranking unavailable');
      }
      // Live like counts can move a game past the cursor between requests.
      // Include page one too: duplicate cards share a keyboard GlobalKey,
      // which can reparent a card out of its earlier grid slot.
      final seen = {
        ..._firstPageGameIds,
        for (final entry in previous) entry.game.gameId,
      };
      state = CommunityLikesPagingState(
        entries: [
          ...previous,
          for (final entry in page.entries)
            if (seen.add(entry.game.gameId)) entry,
        ],
        cursor: page.nextCursor,
      );
    } catch (_) {
      if (mounted) {
        state = CommunityLikesPagingState(
          entries: previous,
          cursor: cursor,
          failed: true,
        );
      }
    }
  }
}
