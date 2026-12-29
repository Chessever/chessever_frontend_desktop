import 'dart:async';

import 'package:chessever/providers/live_refresh.dart';
import 'package:chessever/providers/live_stream_lifecycle_provider.dart';
import 'package:chessever/repository/supabase/game/game_repository.dart';
import 'package:chessever/repository/supabase/group_broadcast/group_broadcast.dart';
import 'package:chessever/repository/supabase/group_broadcast/group_tour_repository.dart';
import 'package:chessever/repository/supabase/round/round.dart';
import 'package:chessever/repository/supabase/round/round_repository.dart';
import 'package:chessever/repository/supabase/settings/settings.dart';
import 'package:chessever/repository/supabase/settings/settings_repository.dart';
import 'package:chessever/repository/supabase/tour/tour.dart';
import 'package:chessever/repository/supabase/tour/tour_repository.dart';
import 'package:chessever/screens/group_event/providers/live_board_activity.dart';
import 'package:flutter/foundation.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';

const liveIndicatorStaleAfter = Duration(hours: 2);
const _liveIndicatorRefreshInterval = Duration(minutes: 1);

/// Shortest time between two server checks caused by the live rounds
/// changing. In a Swiss event rounds and boards come and go every few
/// seconds, and each change cost every open tab an RPC (14 a minute measured
/// during a Titled Tuesday).
final liveLedgerResolveGapProvider = Provider<Duration>(
  (ref) => const Duration(seconds: 15),
);

final configuredLiveGroupBroadcastIdsProvider =
    AutoDisposeStreamProvider<List<String>>(
      (ref) => keepLiveStream(
        ref,
        ref.read(settingsRepositoryProvider).subscribeToLiveGroupBroadcastIds,
      ).distinct((a, b) => setEquals(a.toSet(), b.toSet())),
    );

final _strictLiveGroupBroadcastResolverProvider =
    AutoDisposeProvider<_StrictLiveGroupBroadcastResolver>(
      (ref) => _StrictLiveGroupBroadcastResolver(
        groupBroadcastRepository: ref.read(groupBroadcastRepositoryProvider),
        tourRepository: ref.read(tourRepositoryProvider),
        roundRepository: ref.read(roundRepositoryProvider),
        gameRepository: ref.read(gameRepositoryProvider),
      ),
    );

/// The sections live now, from the settings row [liveGroupBroadcastIdsProvider]
/// reads anyway. Empty until its first answer.
final knownLiveTourIdsProvider = StateProvider<Set<String>>((_) => const {});

/// The live event ids: the settings ledger (re-checked by the RPC), the RPC's
/// between-games events, and events whose boards are moving now.
///
/// The ledger is written by the data hub from Lichess and misses events our
/// own broadcasting service streams (Speed Chess Championship drops out of it
/// between games), so board evidence is added for every event, whatever its
/// source. See `lib/utils/event_liveness.dart`. The boards are swept at most
/// once a minute while the app is visible; a ledger change in between is
/// joined with the last sweep ([LiveBoardActivity]).
final liveGroupBroadcastIdsProvider = AutoDisposeStreamProvider<List<String>>((
  ref,
) {
  final resolver = ref.read(_strictLiveGroupBroadcastResolverProvider);
  final gameRepository = ref.read(gameRepositoryProvider);
  final boards = ref.read(liveBoardActivityProvider);
  final settingsRepository = ref.read(settingsRepositoryProvider);
  final resolveGap = ref.read(liveLedgerResolveGapProvider);
  final controller = StreamController<List<String>>();
  final settingsStream = keepLiveStream(
    ref,
    settingsRepository.subscribeToSettings,
  );
  var configuredLiveEntries = const <String>[];
  var liveRoundIds = const <String>[];
  var hasSettingsSnapshot = false;
  var refreshedAfterRealtimeInterruption = false;
  var resolveRequestId = 0;
  var settingsSnapshotVersion = 0;
  List<String>? lastResolvedIds;
  var lastLedger = const <String>[];
  final ledgerGate = LiveRetryGate();
  DateTime? resolvedAt;
  Timer? pendingResolve;
  var appVisible = true;

  void emit(List<String> nextIds) {
    if (controller.isClosed) {
      return;
    }

    final stableIds = List<String>.unmodifiable(nextIds);
    if (lastResolvedIds != null &&
        setEquals(lastResolvedIds!.toSet(), stableIds.toSet())) {
      return;
    }

    lastResolvedIds = stableIds;
    controller.add(stableIds);
  }

  Future<List<String>> resolveLedger({
    required List<String> configuredLiveEntries,
    required List<String> liveRoundIds,
  }) async {
    // While the server keeps failing, the last answer stands and it is not
    // asked again on every change.
    if (lastLedger.isNotEmpty && !ledgerGate.isOpen(DateTime.now())) {
      return lastLedger;
    }
    try {
      final ids = await resolver.resolveLedger(
        configuredLiveEntries: configuredLiveEntries,
        liveRoundIds: liveRoundIds,
        sweepOnFailure: lastLedger.isEmpty,
      );
      ledgerGate.reset();
      return ids;
    } catch (error, stackTrace) {
      ledgerGate.failed(DateTime.now());
      debugPrint(
        '[StrictLiveEvents] Failed to resolve live event IDs: $error\n$stackTrace',
      );
      return lastLedger;
    }
  }

  Future<void> emitResolvedIds() async {
    if (!hasSettingsSnapshot) {
      return;
    }

    pendingResolve?.cancel();
    pendingResolve = null;
    resolvedAt = DateTime.now();
    final currentRequestId = ++resolveRequestId;
    bool superseded() =>
        controller.isClosed || currentRequestId != resolveRequestId;
    final ledger = await resolveLedger(
      configuredLiveEntries: List<String>.of(configuredLiveEntries),
      liveRoundIds: List<String>.of(liveRoundIds),
    );
    if (superseded()) return;

    final fromBoards = boards.liveEventIds;
    // The ledger just dropped an event that the last sweep still holds: it
    // may be over, or only between games. The boards decide, now.
    final disputed = lastLedger.any(
      (id) => !ledger.contains(id) && (fromBoards?.contains(id) ?? false),
    );
    lastLedger = ledger;
    final sweep = disputed || (appVisible && boards.isDue);

    // The ledger's Live marks do not wait for the boards, unless leaving the
    // boards out would first take away marks they had given.
    if (!sweep || fromBoards != null || (lastResolvedIds?.isEmpty ?? true)) {
      emit(
        mergeLiveEventIds(
          ledger: ledger,
          fromBoards: fromBoards ?? const <String>[],
        ),
      );
    }
    if (!sweep) return;

    await boards.refresh(gameRepository);
    if (superseded()) return;
    emit(
      mergeLiveEventIds(
        ledger: ledger,
        fromBoards: boards.liveEventIds ?? const <String>[],
      ),
    );
  }

  // The settings row is rewritten every few seconds during live rounds, and
  // realtime delivers each write even when only unrelated columns changed.
  // Re-resolving then cost an RPC plus a parse every ~2 s on every page, so
  // stream snapshots whose live ids are unchanged are skipped. The periodic
  // refresh passes [force] so staleness (a round going quiet) is still
  // re-checked against the server once a minute.
  void applySettingsSnapshot(Settings? settings, {bool force = true}) {
    settingsSnapshotVersion += 1;
    final liveTours = {...?settings?.liveTourIds};
    final known = ref.read(knownLiveTourIdsProvider.notifier);
    if (!setEquals(known.state, liveTours)) known.state = liveTours;
    final nextConfigured = List<String>.unmodifiable(
      settings?.liveGroupBroadcastIds ?? const <String>[],
    );
    final nextRoundIds = List<String>.unmodifiable(
      settings?.liveRoundIds ?? const <String>[],
    );
    // The server rewrites the same ids in another order every few seconds;
    // only their contents count.
    final sameEvents = setEquals(
      nextConfigured.toSet(),
      configuredLiveEntries.toSet(),
    );
    final unchanged =
        hasSettingsSnapshot &&
        sameEvents &&
        setEquals(nextRoundIds.toSet(), liveRoundIds.toSet());
    configuredLiveEntries = nextConfigured;
    liveRoundIds = nextRoundIds;
    hasSettingsSnapshot = true;
    refreshedAfterRealtimeInterruption = false;
    if (unchanged && !force) return;
    // Only rounds changed inside events that were already live: one check
    // for all the changes of the next few seconds.
    final last = resolvedAt;
    if (!force && sameEvents && last != null) {
      final wait = resolveGap - DateTime.now().difference(last);
      if (wait > Duration.zero && wait <= resolveGap) {
        pendingResolve ??= Timer(wait, () {
          pendingResolve = null;
          if (!controller.isClosed) unawaited(emitResolvedIds());
        });
        return;
      }
    }
    unawaited(emitResolvedIds());
  }

  Future<void> refreshSettingsSnapshot(String reason) async {
    final requestSnapshotVersion = settingsSnapshotVersion;
    try {
      final settings = await settingsRepository.getSettings();
      if (controller.isClosed ||
          requestSnapshotVersion != settingsSnapshotVersion) {
        return;
      }
      applySettingsSnapshot(settings);
    } catch (error, stackTrace) {
      if (_isRecoverableRealtimeSettingsStreamError(error)) {
        debugPrint(
          '[StrictLiveEvents] Settings snapshot refresh skipped after $reason; keeping cached live IDs: $error',
        );
      } else {
        debugPrint(
          '[StrictLiveEvents] Settings snapshot refresh failed after $reason: $error\n$stackTrace',
        );
      }

      if (!hasSettingsSnapshot) {
        hasSettingsSnapshot = true;
        unawaited(emitResolvedIds());
      }
    }
  }

  // Unblock first-load callers immediately; strict IDs will stream in later.
  emit(const <String>[]);

  unawaited(refreshSettingsSnapshot('startup'));

  final settingsSubscription = settingsStream.listen(
    (settings) => applySettingsSnapshot(settings, force: false),
    onError: (Object error, StackTrace stackTrace) {
      if (_isRecoverableRealtimeSettingsStreamError(error)) {
        if (!refreshedAfterRealtimeInterruption) {
          refreshedAfterRealtimeInterruption = true;
          unawaited(refreshSettingsSnapshot('realtime interruption'));
        }
        return;
      }

      debugPrint(
        '[StrictLiveEvents] Settings stream failed: $error\n$stackTrace',
      );
      unawaited(refreshSettingsSnapshot('stream error'));
    },
  );

  // Nobody sees a Live mark in a minimised window or a hidden browser tab.
  // The refresh stops there and runs again on return.
  ref.listen<bool>(liveGameStreamingLifecycleProvider, (previous, visible) {
    appVisible = visible;
    if (previous == false && visible) {
      unawaited(refreshSettingsSnapshot('return to the app'));
    }
  }, fireImmediately: true);

  final refreshTimer = Timer.periodic(_liveIndicatorRefreshInterval, (_) {
    if (!appVisible) return;
    // Re-read settings. Re-resolving the last snapshot cannot see a Titled
    // Tuesday that went live if realtime missed the settings row update.
    unawaited(refreshSettingsSnapshot('periodic refresh'));
  });

  ref.onDispose(() {
    refreshTimer.cancel();
    pendingResolve?.cancel();
    unawaited(settingsSubscription.cancel());
    unawaited(controller.close());
  });

  return controller.stream;
});

@visibleForTesting
bool isRecoverableRealtimeSettingsStreamError(Object error) =>
    _isRecoverableRealtimeSettingsStreamError(error);

bool _isRecoverableRealtimeSettingsStreamError(Object error) {
  final message = error.toString();
  return message.contains('RealtimeSubscribeException') &&
      (message.contains('RealtimeSubscribeStatus.channelError') ||
          message.contains('RealtimeSubscribeStatus.timedOut'));
}

class _StrictLiveGroupBroadcastResolver {
  const _StrictLiveGroupBroadcastResolver({
    required this.groupBroadcastRepository,
    required this.tourRepository,
    required this.roundRepository,
    required this.gameRepository,
  });

  final GroupBroadcastRepository groupBroadcastRepository;
  final TourRepository tourRepository;
  final RoundRepository roundRepository;
  final GameRepository gameRepository;

  /// The settings ledger's live events and the RPC's between-games events.
  Future<List<String>> resolveLedger({
    required List<String> configuredLiveEntries,
    required List<String> liveRoundIds,
    bool sweepOnFailure = true,
  }) async {
    if (liveRoundIds.isEmpty) {
      // Still ask the RPC: its between-games branch does not read the
      // settings row.
      List<String> betweenGames = const <String>[];
      try {
        betweenGames = await gameRepository.getStrictLiveGroupBroadcastIds(
          liveRoundIds: const <String>[],
          staleAfterSeconds: liveIndicatorStaleAfter.inSeconds,
        );
      } catch (error) {
        debugPrint('[StrictLiveEvents] between-games RPC failed: $error');
      }
      // The For You Live filter uses settings.live_group_broadcast_ids
      // directly. Keep that list when live_round_ids is empty so Live first
      // and the Current-tab Live filter see the same events.
      return mergeLiveEventIds(
        ledger: fallbackConfiguredLiveGroupBroadcastIds(configuredLiveEntries),
        fromBoards: betweenGames,
      );
    }

    try {
      final rpcIds = await gameRepository.getStrictLiveGroupBroadcastIds(
        liveRoundIds: liveRoundIds,
        staleAfterSeconds: liveIndicatorStaleAfter.inSeconds,
      );
      return List<String>.unmodifiable(rpcIds);
    } catch (error, stackTrace) {
      // The sweep is five more reads on a server that is already failing, so
      // it is only for a page that knows no live event yet.
      if (!sweepOnFailure) rethrow;
      debugPrint(
        '[StrictLiveEvents] live-id RPC failed; using client sweep: $error\n$stackTrace',
      );
    }

    final liveRounds = await roundRepository.getRoundsByIds(liveRoundIds);
    if (liveRounds.isEmpty) {
      return const <String>[];
    }

    final liveTours = await tourRepository.getToursByIds(
      liveRounds.map((round) => round.tourId).toSet().toList(growable: false),
    );
    final candidateLiveEntries = {
      ...configuredLiveEntries,
      ...liveTours
          .map((tour) => tour.groupBroadcastId)
          .whereType<String>()
          .where((id) => id.isNotEmpty),
    }.toList(growable: false);
    if (candidateLiveEntries.isEmpty) {
      return const <String>[];
    }

    final configuredBroadcasts = await groupBroadcastRepository
        .getGroupBroadcastsByIdsOrNames(candidateLiveEntries);
    if (configuredBroadcasts.isEmpty) {
      return const <String>[];
    }

    final toursByGroupBroadcastId = await tourRepository
        .getToursByGroupBroadcastIds(
          configuredBroadcasts
              .map((broadcast) => broadcast.id)
              .toList(growable: false),
        );
    if (toursByGroupBroadcastId.isEmpty) {
      return const <String>[];
    }

    final latestMoveTimesByRoundId = await gameRepository
        .getLatestLastMoveTimesByRoundIds(
          liveRounds.map((round) => round.id).toList(growable: false),
        );

    return computeStrictLiveGroupBroadcastIds(
      broadcasts: configuredBroadcasts,
      configuredLiveEntries: candidateLiveEntries,
      toursByGroupBroadcastId: toursByGroupBroadcastId,
      liveRounds: liveRounds,
      latestMoveTimesByRoundId: latestMoveTimesByRoundId,
    );
  }
}

/// [ledger] first, in its order, then ids only [fromBoards] holds. Blank
/// ids and duplicates are dropped.
@visibleForTesting
List<String> mergeLiveEventIds({
  required Iterable<String> ledger,
  required Iterable<String> fromBoards,
}) {
  final ids = <String>{
    for (final id in ledger)
      if (id.trim().isNotEmpty) id.trim(),
    for (final id in fromBoards)
      if (id.trim().isNotEmpty) id.trim(),
  };
  return List<String>.unmodifiable(ids);
}

@visibleForTesting
List<String> fallbackConfiguredLiveGroupBroadcastIds(
  Iterable<String> configuredLiveEntries,
) {
  return configuredLiveEntries
      .map((id) => id.trim())
      .where((id) => id.isNotEmpty)
      .toList(growable: false);
}

@visibleForTesting
bool matchesConfiguredLiveGroup(
  GroupBroadcast broadcast,
  Iterable<String> configuredLiveEntries,
) {
  return configuredLiveEntries.contains(broadcast.id) ||
      configuredLiveEntries.contains(broadcast.name);
}

@visibleForTesting
bool isFreshLiveRoundActivity({
  required DateTime? activityAt,
  required DateTime now,
  Duration staleAfter = liveIndicatorStaleAfter,
}) {
  if (activityAt == null) {
    return false;
  }

  return !now.isAfter(activityAt.add(staleAfter));
}

@visibleForTesting
List<String> computeStrictLiveGroupBroadcastIds({
  required List<GroupBroadcast> broadcasts,
  required Iterable<String> configuredLiveEntries,
  required Map<String, List<Tour>> toursByGroupBroadcastId,
  required List<Round> liveRounds,
  required Map<String, DateTime> latestMoveTimesByRoundId,
  DateTime? now,
  Duration staleAfter = liveIndicatorStaleAfter,
}) {
  if (broadcasts.isEmpty || liveRounds.isEmpty) {
    return const <String>[];
  }

  final effectiveNow = now ?? DateTime.now();
  final tourIdToGroupBroadcastId = <String, String>{};
  for (final entry in toursByGroupBroadcastId.entries) {
    for (final tour in entry.value) {
      tourIdToGroupBroadcastId[tour.id] = entry.key;
    }
  }

  final liveRoundsByGroupBroadcastId = <String, List<Round>>{};
  for (final round in liveRounds) {
    final groupBroadcastId = tourIdToGroupBroadcastId[round.tourId];
    if (groupBroadcastId == null) {
      continue;
    }
    liveRoundsByGroupBroadcastId
        .putIfAbsent(groupBroadcastId, () => <Round>[])
        .add(round);
  }

  final strictLiveIds = <String>[];
  for (final broadcast in broadcasts) {
    if (!matchesConfiguredLiveGroup(broadcast, configuredLiveEntries)) {
      continue;
    }

    final rounds = liveRoundsByGroupBroadcastId[broadcast.id];
    if (rounds == null || rounds.isEmpty) {
      continue;
    }

    final hasFreshActivity = rounds.any((round) {
      final activityAt = latestMoveTimesByRoundId[round.id] ?? round.startsAt;
      return isFreshLiveRoundActivity(
        activityAt: activityAt,
        now: effectiveNow,
        staleAfter: staleAfter,
      );
    });

    if (hasFreshActivity) {
      strictLiveIds.add(broadcast.id);
    }
  }

  return List<String>.unmodifiable(strictLiveIds);
}
