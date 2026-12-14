import 'dart:async';

import 'package:hooks_riverpod/hooks_riverpod.dart';

import 'package:chessever/desktop/state/signed_out_events_presentation.dart';
import 'package:chessever/desktop/state/tournament_live_first.dart';
import 'package:chessever/providers/for_you_games_logic.dart';
import 'package:chessever/providers/for_you_games_provider.dart';
import 'package:chessever/repository/supabase/game/game_repository.dart';
import 'package:chessever/repository/supabase/game/games.dart';
import 'package:chessever/repository/supabase/group_broadcast/group_tour_repository.dart';
import 'package:chessever/screens/group_event/model/tour_event_card_model.dart';
import 'package:chessever/screens/group_event/providers/sorting_all_event_provider.dart';

/// Public broadcast reads for Home before the visitor has an account.
/// Current event boards fill the feed when no live boards are available.
final visitorLiveFeedProvider =
    FutureProvider.autoDispose<SignedOutEventsPresentationData>((ref) async {
      final games = ref.watch(gameRepositoryProvider);
      final broadcasts = ref.watch(groupBroadcastRepositoryProvider);
      final timer = Timer(const Duration(minutes: 1), ref.invalidateSelf);
      ref.onDispose(timer.cancel);

      final now = DateTime.now();
      final rows = await games.getTopLiveGames(
        limit: 120,
        activeSince: now.subtract(liveFirstGameActivityWindow),
      );
      final live =
          rows
              .where(
                (game) =>
                    game.lastMove?.trim().isNotEmpty == true &&
                    isFreshLiveGame(
                      isOngoing: smartEventLiveGameStatuses.contains(
                        game.status,
                      ),
                      lastMoveTime: game.lastMoveTime,
                      now: now,
                      staleAfter: liveFirstGameActivityWindow,
                    ),
              )
              .toList();
      final groupsByTour = await broadcasts.getTourToGroupBroadcastMapping(
        {for (final game in live) game.tourId}.toList(),
      );
      final gamesByEvent = <String, List<Games>>{};
      for (final game in live) {
        if (groupsByTour[game.tourId] case final eventId?) {
          gamesByEvent.putIfAbsent(eventId, () => []).add(game);
        }
      }
      final snapshots = <String, ForYouEventGamesSnapshot>{};
      for (final entry in gamesByEvent.entries) {
        final snapshot = buildForYouTopGamesSnapshot(
          eventId: entry.key,
          games: entry.value,
          maxGames: kDesktopForYouGamesPerEvent,
        );
        if (snapshot.hasGames) snapshots[entry.key] = snapshot;
      }
      final liveIds = snapshots.keys.toList();
      final groups = await broadcasts.getGroupBroadcastsWithElo(liveIds);
      final events = [
        for (final group in groups.values)
          GroupEventCardModel.fromGroupBroadcast(group, liveIds),
      ]..sort(compareGroupEventsByRating);
      if (events.isEmpty) {
        return _loadCurrentEventPreviews(games, broadcasts, now);
      }
      return SignedOutEventsPresentationData(
        capturedAt: now,
        forYouEvents: AsyncData(events),
        snapshots: snapshots,
      );
    });

Future<SignedOutEventsPresentationData> _loadCurrentEventPreviews(
  GameRepository games,
  GroupBroadcastRepository broadcasts,
  DateTime capturedAt,
) async {
  final current = await broadcasts.getCurrentGroupBroadcasts();
  final ranked = [
    for (final group in current)
      GroupEventCardModel.fromGroupBroadcast(group, const []),
  ]..sort(compareGroupEventsByRating);
  final events = prioritizePinnedTours(ranked, const {});
  final previews = await Future.wait(
    events.take(12).map((event) async {
      final tourIds = await broadcasts.getTourIdsForGroupBroadcast(event.id);
      final rows = await games.getForYouEventGames(
        tourIds: tourIds,
        neededCount: kDesktopForYouGamesPerEvent,
      );
      final snapshot = buildForYouTopGamesSnapshot(
        eventId: event.id,
        games: rows,
        maxGames: kDesktopForYouGamesPerEvent,
      );
      return (event: event, snapshot: snapshot);
    }),
  );
  return SignedOutEventsPresentationData(
    capturedAt: capturedAt,
    forYouEvents: AsyncData([
      for (final preview in previews)
        if (preview.snapshot.hasGames) preview.event,
    ]),
    snapshots: {
      for (final preview in previews)
        if (preview.snapshot.hasGames) preview.event.id: preview.snapshot,
    },
  );
}
