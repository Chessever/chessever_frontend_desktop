import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';

import 'package:chessever/providers/for_you_games_logic.dart';
import 'package:chessever/providers/for_you_games_provider.dart';

export 'package:chessever/providers/for_you_games_logic.dart'
    show isFreshLiveGame, liveEventIdsFromForYouSnapshots;
import 'package:chessever/providers/group_event_category.dart';
import 'package:chessever/providers/live_refresh.dart';
import 'package:chessever/repository/sqlite/app_database.dart';
import 'package:chessever/repository/supabase/game/game_repository.dart';
import 'package:chessever/repository/supabase/group_broadcast/group_tour_repository.dart';
import 'package:chessever/screens/group_event/providers/live_event_feed.dart';
import 'package:chessever/screens/group_event/providers/live_group_broadcast_id_provider.dart';

const String tournamentLiveFirstPreferenceKey =
    'desktop_tournaments_live_first_v2';

abstract interface class TournamentLiveFirstStore {
  Future<bool?> read();

  Future<void> write(bool value);
}

class SqliteTournamentLiveFirstStore implements TournamentLiveFirstStore {
  SqliteTournamentLiveFirstStore({AppDatabase? database})
    : _database = database ?? AppDatabase.instance;

  final AppDatabase _database;

  @override
  Future<bool?> read() => _database.getBool(tournamentLiveFirstPreferenceKey);

  @override
  Future<void> write(bool value) =>
      _database.setBool(tournamentLiveFirstPreferenceKey, value);
}

final tournamentLiveFirstStoreProvider = Provider<TournamentLiveFirstStore>(
  (ref) => SqliteTournamentLiveFirstStore(),
);

final tournamentLiveFirstProvider =
    StateNotifierProvider<TournamentLiveFirstController, bool>((ref) {
      return TournamentLiveFirstController(
        ref.watch(tournamentLiveFirstStoreProvider),
        // The feed providers own the queries, so the persisted desktop
        // preference is mirrored down into the data layer instead of the
        // providers reaching up into desktop state. Flipping it reorders the
        // loaded feed synchronously and reconciles off-page live events in the
        // background.
        onChanged:
            (value) =>
                ref.read(liveFirstOrderingProvider.notifier).state = value,
      );
    });

class TournamentLiveFirstController extends StateNotifier<bool> {
  TournamentLiveFirstController(this._store, {this.onChanged}) : super(false) {
    restored = _restore();
  }

  final TournamentLiveFirstStore _store;
  final void Function(bool value)? onChanged;
  late final Future<void> restored;
  bool _userChanged = false;

  Future<void> _restore() async {
    try {
      final saved = await _store.read();
      if (!mounted || _userChanged || saved == null) return;
      state = saved;
      onChanged?.call(saved);
    } catch (error) {
      debugPrint('Tournament Live first preference restore failed: $error');
    }
  }

  Future<void> setEnabled(bool value) async {
    _userChanged = true;
    if (mounted) state = value;
    onChanged?.call(value);
    try {
      await _store.write(value);
    } catch (error) {
      debugPrint('Tournament Live first preference save failed: $error');
    }
  }

  Future<void> toggle() => setEnabled(!state);
}

bool shouldShowTournamentLiveFirst(GroupEventCategory category) =>
    category != GroupEventCategory.past &&
    category != GroupEventCategory.upcoming;

/// Same activity window the Live smart collection uses when it actually
/// finds boards. The older two-hour badge window missed events the Live
/// filter still treats as live.
const Duration liveFirstGameActivityWindow = Duration(hours: 8);

const _liveGameEventIdsRefreshInterval = Duration(minutes: 1);

/// The last answer of a live-id poll, which stands while the server fails.
class _LastLiveIds {
  Set<String> ids = const <String>{};
  int failures = 0;
}

final _lastQueriedLiveIdsProvider = Provider((ref) => _LastLiveIds());
final _lastLiveFilterIdsProvider = Provider((ref) => _LastLiveIds());

/// Event IDs that currently have a live game.
///
/// Runs the unscoped sweep *always*: For You pages 20 events at a time ordered
/// by rating, so the live event Live first exists to surface is routinely one
/// the feed has not loaded yet. A query scoped to the rows already on screen
/// can never return it, which left the toggle a visual no-op. The visible-id
/// pass is kept as a second query on For You so a global slice of `games` can
/// still not miss an event the user is actually looking at; the two results are
/// unioned. Uses the Live collection's 8-hour window and `*` / `ongoing` /
/// `live` statuses.
final queriedLiveGameEventIdsProvider = AutoDisposeFutureProvider<Set<String>>((
  ref,
) async {
  final poll = LivePoll(ref, every: _liveGameEventIdsRefreshInterval);
  final last = ref.read(_lastQueriedLiveIdsProvider);
  var failed = false;

  final category = ref.watch(selectedGroupCategoryProvider);
  // Only the loaded ids matter. Watching the whole state re-ran both RPCs on
  // every emission (each `isLoading` flip, page, hydration and error), so
  // one refresh() cost two extra query pairs and every loadMore another.
  final visibleIds =
      ref
          .watch(
            forYouEventsProvider.select(
              (state) => LiveEventIdSet(<String>{
                for (final event in state.events)
                  if (event.id.isNotEmpty) event.id,
              }),
            ),
          )
          .ids;
  final repository = ref.watch(gameRepositoryProvider);

  final ids = <String>{};
  Future<void> collect({List<String>? eventIds}) async {
    try {
      ids.addAll(
        await repository.getGroupBroadcastIdsWithLiveGames(
          eventIds: eventIds,
          staleAfterSeconds: liveFirstGameActivityWindow.inSeconds,
        ),
      );
    } catch (error) {
      failed = true;
      debugPrint('Live-first games query failed: $error');
    }
  }

  await collect();
  if (!failed &&
      category == GroupEventCategory.forYou &&
      visibleIds.isNotEmpty) {
    await collect(eventIds: visibleIds.toList());
  }
  if (failed) {
    poll.failed(++last.failures, every: _liveGameEventIdsRefreshInterval);
    return {...last.ids, ...ids};
  }
  last.failures = 0;
  return last.ids = ids;
});

/// Pre-loads live events the For You feed has not paged in yet, and re-ranks
/// when an event goes live that the last cohort query predates.
///
/// The feed pages 20 at a time ordered by rating, and a live event frequently
/// sits well below that window (a live club event can rank 25th), so the row
/// has to exist before anything can rank it. Hydration pulls it in and
/// re-derives its live category; it never decides position.
///
/// Position is decided by a query. When Live first is on and an id shows up
/// that the ranked cohort does not contain, `refreshLiveFirstOrder` asks
/// Supabase again rather than promoting the card locally — so what the user
/// sees is always an ordering the server produced.
final tournamentLiveEventPrefetchProvider = Provider.autoDispose<void>((ref) {
  // Keyed by the ids, not the Set instance. The union is rebuilt (a new Set)
  // whenever any input republishes, above all the snapshot cache, which is
  // replaced on every realtime move in a displayed event; without this every
  // live move re-ran hydration and, with Live first on, a ranking refresh.
  final liveIds =
      ref
          .watch(tournamentLiveGameEventIdsProvider.select(LiveEventIdSet.new))
          .ids;
  if (liveIds.isEmpty) return;

  // Also re-run when the feed publishes rows (a page fetch re-derives each
  // row's category from its own live ids, and hydration restores the wider
  // signal) or a filter change replaces the notifier. A publish is a new
  // events list; loading flips and snapshot ticks keep the same list.
  ref.watch(forYouEventsProvider.select((state) => state.events));
  final notifier = ref.read(forYouEventsProvider.notifier);
  // Off the build phase: this provider is read during a widget build and
  // `hydrateEvents` publishes new feed state. Pass every live id, not only
  // missing ones, so an already-loaded upcoming row that just went live is
  // recategorized without a restart.
  Future.microtask(() async {
    await notifier.hydrateEvents(liveIds);
    await notifier.refreshLiveFirstOrder(liveIds);
  });
});

/// The same event IDs the For You "Live" status filter returns.
final forYouLiveFilterEventIdsProvider = AutoDisposeFutureProvider<Set<String>>(
  (ref) async {
    final poll = LivePoll(ref, every: _liveGameEventIdsRefreshInterval);
    final last = ref.read(_lastLiveFilterIdsProvider);

    try {
      final broadcasts = await ref
          .watch(groupBroadcastRepositoryProvider)
          .getLiveFirstGroupBroadcasts(limit: 100);
      last.failures = 0;
      return last.ids = {
        for (final broadcast in broadcasts)
          if (broadcast.id.isNotEmpty) broadcast.id,
      };
    } catch (error) {
      debugPrint('Live-first For You live filter query failed: $error');
      poll.failed(++last.failures, every: _liveGameEventIdsRefreshInterval);
      return last.ids;
    }
  },
);

/// Union of every signal the Live filter already trusts, plus live boards
/// already painted on For You cards.
final tournamentLiveGameEventIdsProvider = Provider.autoDispose<Set<String>>((
  ref,
) {
  return mergeTournamentLiveEventIds(
    configuredIds:
        ref.watch(configuredLiveGroupBroadcastIdsProvider).valueOrNull ??
        const <String>[],
    strictIds:
        ref.watch(liveGroupBroadcastIdsProvider).valueOrNull ??
        const <String>[],
    queriedIds:
        ref.watch(queriedLiveGameEventIdsProvider).valueOrNull ??
        const <String>{},
    liveFilterIds:
        ref.watch(forYouLiveFilterEventIdsProvider).valueOrNull ??
        const <String>{},
    snapshotIds: liveEventIdsFromForYouSnapshots(
      ref.watch(forYouTopGamesSnapshotCacheProvider),
    ),
  );
});

/// A set of event ids compared by content, so a provider can be selected on
/// the ids it carries rather than on the identity of a freshly built Set.
@immutable
class LiveEventIdSet {
  const LiveEventIdSet(this.ids);

  final Set<String> ids;

  @override
  bool operator ==(Object other) =>
      other is LiveEventIdSet && setEquals(other.ids, ids);

  @override
  int get hashCode => Object.hashAllUnordered(ids);
}

/// Combines Live-filter IDs, settings IDs, and live-game queries.
@visibleForTesting
Set<String> mergeTournamentLiveEventIds({
  Iterable<String> configuredIds = const [],
  Iterable<String> strictIds = const [],
  Iterable<String> queriedIds = const [],
  Iterable<String> liveFilterIds = const [],
  Iterable<String> snapshotIds = const [],
}) {
  return {
    for (final id in configuredIds)
      if (id.isNotEmpty) id,
    for (final id in strictIds)
      if (id.isNotEmpty) id,
    for (final id in queriedIds)
      if (id.isNotEmpty) id,
    for (final id in liveFilterIds)
      if (id.isNotEmpty) id,
    for (final id in snapshotIds)
      if (id.isNotEmpty) id,
  };
}

// Live-first ordering happens in the data layer inside the feed providers
// (`ForYouNotifier` and `_GroupEventScreenController`). Toggling the switch
// reorders already-loaded and prefetched events synchronously via
// `orderEventsByLiveCohort` (0 ms UI latency), while `getLiveFirstGroupBroadcasts`
// reconciles any off-page live events in the background.
