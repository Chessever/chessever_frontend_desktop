import 'dart:async';

import 'package:flutter/foundation.dart';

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

/// Whether a signed-out visitor's Home shows [visitorLiveFeedProvider]
/// instead of the shared For You feed: only when that feed failed and has
/// nothing to show.
///
/// A visitor reads the same For You feed as a signed-in reader (the For You
/// RPCs are granted to anon), with no favourites. This feed is the fallback
/// for a failed read, for example a server that has not got the grant yet.
bool visitorNeedsForYouFallback(ForYouState state) =>
    state.error != null && state.events.isEmpty && !state.isLoading;

/// Public broadcast reads for Home when the For You feed fails for a
/// signed-out visitor ([visitorNeedsForYouFallback]). Current event boards
/// fill it when no live boards are available.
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
      await _fillMatchPlayRows(games, gamesByEvent);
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

/// Pairs read per refresh at most, so the request stays a short URL.
const int _kVisitorMatchPlayPairLimit = 60;

/// Rows a match-play round contributes per refresh, newest first.
const int _kVisitorMatchPlayRoundRows = kDesktopForYouGamesPerEvent * 4;

/// A live board's row also holds the earlier games of its match-play round,
/// as `get_for_you_top_games` returns them. Two public reads, inside the existing
/// one-minute refresh: one lean read of the live pairs' games (the gate), then
/// the recent games of the rounds where a pair repeats. A row whose live
/// boards already fill it, or whose round is not match-play, is untouched.
Future<void> _fillMatchPlayRows(
  GameRepository games,
  Map<String, List<Games>> gamesByEvent,
) async {
  final pairs = <ForYouRoundPair>[];
  final eventByRound = <String, String>{};
  for (final entry in gamesByEvent.entries) {
    if (entry.value.length >= kDesktopForYouGamesPerEvent) continue;
    for (final game in entry.value) {
      final pair = visitorRoundPairOf(game);
      if (pair == null || pairs.length >= _kVisitorMatchPlayPairLimit) continue;
      pairs.add(pair);
      eventByRound.putIfAbsent(game.roundId, () => entry.key);
    }
  }
  if (pairs.isEmpty) return;
  try {
    final rounds = matchPlayRoundIdsOf(
      await games.getForYouRoundPairGames(pairs),
    );
    if (rounds.isEmpty) return;
    final recent = await games.getForYouRecentRoundGames(
      roundIds: rounds.toList(),
      perRound: _kVisitorMatchPlayRoundRows,
    );
    final recentByEvent = <String, List<Games>>{};
    for (final game in recent) {
      if (!rounds.contains(game.roundId)) continue;
      final eventId = eventByRound[game.roundId];
      if (eventId == null) continue;
      recentByEvent.putIfAbsent(eventId, () => []).add(game);
    }
    for (final entry in recentByEvent.entries) {
      final live = gamesByEvent[entry.key];
      if (live == null) continue;
      gamesByEvent[entry.key] = orderVisitorMatchPlayRow(
        live: live,
        roundGames: entry.value,
      );
    }
  } catch (error) {
    // The live boards alone are still a correct row.
    debugPrint('[visitorLiveFeed] match-play fill skipped: $error');
  }
}

/// The pair of [game] in its source round, or null without two players.
@visibleForTesting
ForYouRoundPair? visitorRoundPairOf(Games game) {
  final players = game.players ?? const <Player>[];
  if (players.length < 2 || game.roundId.isEmpty) return null;
  final white = players[0];
  final black = players[1];
  if (white.name.trim().isEmpty || black.name.trim().isEmpty) return null;
  return (
    roundId: game.roundId,
    whiteFideId: white.fideId,
    blackFideId: black.fideId,
    whiteName: white.name,
    blackName: black.name,
  );
}

/// Rounds where one unordered pair has 2+ games: match-play rounds.
@visibleForTesting
Set<String> matchPlayRoundIdsOf(Iterable<ForYouPairGameRef> rows) {
  final seen = <String>{};
  final rounds = <String>{};
  for (final row in rows) {
    final ids = row.fideIds.where((id) => id > 0).toSet();
    final key =
        ids.length == 2
            ? _fidePairKey(ids.first, ids.last)
            : _namePairKey(row.whiteName, row.blackName);
    if (key == null) continue;
    if (!seen.add('${row.roundId}\u0000$key')) rounds.add(row.roundId);
  }
  return rounds;
}

/// The order `get_for_you_top_games` gives a match-play round: the live
/// boards first (as they came), then the rest of the live match, then the
/// most recently active match, each match newest game first.
@visibleForTesting
List<Games> orderVisitorMatchPlayRow({
  required List<Games> live,
  required Iterable<Games> roundGames,
}) {
  final liveIds = {for (final game in live) game.id};
  final rest = <String, Games>{};
  for (final game in roundGames) {
    if (liveIds.contains(game.id) || game.lastMoveTime == null) continue;
    rest.putIfAbsent(game.id, () => game);
  }
  if (rest.isEmpty) return live;

  final livePairs = {
    for (final game in live)
      if (_gamePairKey(game) case final key?) key,
  };
  final activity = <String, DateTime>{};
  for (final game in [...live, ...rest.values]) {
    final key = _gamePairKey(game);
    final time = game.lastMoveTime;
    if (key == null || time == null) continue;
    final known = activity[key];
    if (known == null || time.isAfter(known)) activity[key] = time;
  }

  int compare(Games a, Games b) {
    final keyA = _gamePairKey(a) ?? '';
    final keyB = _gamePairKey(b) ?? '';
    final liveA = livePairs.contains(keyA) ? 0 : 1;
    final liveB = livePairs.contains(keyB) ? 0 : 1;
    if (liveA != liveB) return liveA - liveB;
    final byActivity = _newestFirst(activity[keyA], activity[keyB]);
    if (byActivity != 0) return byActivity;
    final byPair = keyA.compareTo(keyB);
    if (byPair != 0) return byPair;
    final byTime = _newestFirst(a.lastMoveTime, b.lastMoveTime);
    if (byTime != 0) return byTime;
    final byBoard = (a.boardNr ?? 1 << 30).compareTo(b.boardNr ?? 1 << 30);
    if (byBoard != 0) return byBoard;
    return a.id.compareTo(b.id);
  }

  return [...live, ...rest.values.toList()..sort(compare)];
}

int _newestFirst(DateTime? a, DateTime? b) {
  if (a == null && b == null) return 0;
  if (a == null) return 1;
  if (b == null) return -1;
  return b.compareTo(a);
}

String? _gamePairKey(Games game) {
  final pair = visitorRoundPairOf(game);
  if (pair == null) return null;
  if (pair.whiteFideId > 0 && pair.blackFideId > 0) {
    return _fidePairKey(pair.whiteFideId, pair.blackFideId);
  }
  return _namePairKey(pair.whiteName, pair.blackName);
}

String? _fidePairKey(int a, int b) {
  if (a == b) return null;
  return a < b ? 'f:$a-$b' : 'f:$b-$a';
}

String? _namePairKey(String white, String black) {
  final a = white.trim().toLowerCase();
  final b = black.trim().toLowerCase();
  if (a.isEmpty || b.isEmpty || a == b) return null;
  return a.compareTo(b) < 0 ? 'n:$a|$b' : 'n:$b|$a';
}
