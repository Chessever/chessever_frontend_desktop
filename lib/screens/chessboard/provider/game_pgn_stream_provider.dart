import 'dart:async';

import 'package:chessever/desktop/services/direct_broadcast_stream.dart';
import 'package:chessever/providers/live_refresh.dart';
import 'package:chessever/providers/live_stream_lifecycle_provider.dart';
import 'package:chessever/repository/supabase/game/game_stream_repository.dart';
import 'package:chessever/screens/chessboard/provider/live_feed_catch_up.dart';
import 'package:chessever/screens/tour_detail/games_tour/models/games_tour_model.dart';
import 'package:chessever/screens/tour_detail/games_tour/utils/live_game_position_resolver.dart';
import 'package:chessever/screens/tour_detail/games_tour/widgets/game_card_wrapper/live_game_card_provider.dart'
    show baseGameProvider;
import 'package:flutter/foundation.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';

@immutable
class LiveStreamArrival<T> {
  const LiveStreamArrival({
    required this.value,
    required this.sessionEpoch,
    required this.sequence,
    required this.isFallback,
  });

  final T value;

  /// Increments whenever lifecycle pause/resume recreates the remote channel.
  final int sessionEpoch;

  /// One-based diagnostic arrival index within the current remote channel.
  /// Supabase's table stream emits full query snapshots and does not identify
  /// whether any sequence number came from an initial select, reconnect, or
  /// mutation. Never use this value as position authority.
  final int sequence;
  final bool isFallback;
}

/// Stream provider for PGN updates of a specific game.
/// Auto-disposes when the widget is no longer in view.
final gamePgnStreamProvider = AutoDisposeStreamProvider.family<String?, String>(
  (ref, gameId) {
    return _lifecycleRetainedStream(
      ref: ref,
      initialValue: null,
      createSource:
          () => ref.read(gameStreamRepositoryProvider).subscribeToPgn(gameId),
    );
  },
);

/// Comprehensive game updates stream for live data (FEN, PGN, clocks, status).
///
/// Focused board views may use a single-game stream. Multi-game broadcast
/// surfaces must use [gameUpdatesBatchStreamProvider] so they do not exceed
/// Supabase's channel limits.
final gameUpdatesStreamProvider = AutoDisposeStreamProvider.family<
  Map<String, dynamic>?,
  String
>((ref, gameId) {
  // Board surfaces consume this legacy-Map view; live cards consume the typed
  // [liveGameUpdateStreamProvider]. Re-emit that SAME provider here so the board
  // and its card share ONE Supabase Realtime channel per game (Riverpod dedups
  // the family instance) instead of opening a second independent subscription
  // that could deliver the same row a beat apart — the source of the open board
  // and its card briefly disagreeing. The upstream provider already
  // `.distinct()`s identical rows.
  final controller = StreamController<Map<String, dynamic>?>();
  ref.onDispose(controller.close);
  ref.listen<AsyncValue<LiveGameUpdate?>>(
    liveGameUpdateStreamProvider(gameId),
    (_, next) => next.when(
      data: (update) => controller.add(update?.toLegacyMap()),
      error: controller.addError,
      loading: () {},
    ),
    fireImmediately: true,
  );
  return controller.stream;
});

final liveGameUpdateArrivalStreamProvider = AutoDisposeStreamProvider.family<
  LiveStreamArrival<LiveGameUpdate?>,
  String
>((ref, gameId) {
  return _lifecycleRetainedArrivalStream(
    ref: ref,
    initialValue: null,
    createSource:
        () => ref
            .read(gameStreamRepositoryProvider)
            .subscribeToLiveGameUpdate(gameId),
  );
});

final liveGameUpdateStreamProvider =
    AutoDisposeStreamProvider.family<LiveGameUpdate?, String>((ref, gameId) {
      final controller = StreamController<LiveGameUpdate?>();
      ref.onDispose(controller.close);
      ref.listen<AsyncValue<LiveStreamArrival<LiveGameUpdate?>>>(
        liveGameUpdateArrivalStreamProvider(gameId),
        (_, next) => next.when(
          data: (arrival) => controller.add(arrival.value),
          error: controller.addError,
          loading: () {},
        ),
        fireImmediately: true,
      );
      return controller.stream;
    });

@immutable
class LiveGamesBatchKey {
  LiveGamesBatchKey({
    required this.scopeId,
    required Iterable<String> gameIds,
    this.roundId,
    this.tourId,
  }) : gameIds = List.unmodifiable(
         gameIds.where((id) => id.isNotEmpty).toSet().toList()..sort(),
       );

  final String scopeId;
  final List<String> gameIds;
  final String? roundId;
  final String? tourId;

  bool get isScopedFilter =>
      (roundId != null && roundId!.isNotEmpty) ||
      (tourId != null && tourId!.isNotEmpty);

  bool contains(String gameId) {
    return gameIds.contains(gameId) || (isScopedFilter && gameId.isNotEmpty);
  }

  @override
  bool operator ==(Object other) {
    if (identical(this, other)) return true;
    if (other is! LiveGamesBatchKey) return false;
    if (other.scopeId != scopeId ||
        other.roundId != roundId ||
        other.tourId != tourId ||
        other.gameIds.length != gameIds.length) {
      return false;
    }
    for (var i = 0; i < gameIds.length; i++) {
      if (gameIds[i] != other.gameIds[i]) return false;
    }
    return true;
  }

  @override
  int get hashCode =>
      Object.hash(scopeId, roundId, tourId, Object.hashAll(gameIds));
}

int? _plyOfLiveUpdate(LiveGameUpdate update) {
  if (update.directPly != null) return update.directPly;
  final pgnPly = resolveFinalPositionFromPgn(update.pgn)?.moveCount;
  final fenPly = plyFromFen(update.fen);
  if (pgnPly == null) return fenPly;
  if (fenPly == null) return pgnPly;
  return pgnPly > fenPly ? pgnPly : fenPly;
}

/// Applies a compact direct-stream delta onto the latest retained row for a
/// game while preserving fields omitted by the delta and keeping
/// `isFullRow: false` (never clearing PGN unless [delta.isDirectCorrection]).
@visibleForTesting
LiveGameUpdate mergeDirectDeltaOntoRow({
  required LiveGameUpdate delta,
  required LiveGameUpdate? current,
}) {
  final currentIsFinished = GameStatus.fromString(current?.status).isFinished;
  final deltaIsFinished = GameStatus.fromString(delta.status).isFinished;
  final currentPly = current == null ? null : _plyOfLiveUpdate(current);
  final keepFinishedStatus =
      !delta.isDirectCorrection &&
      currentIsFinished &&
      !deltaIsFinished &&
      delta.directPly != null &&
      current != null &&
      (currentPly == null || delta.directPly! > currentPly);
  return LiveGameUpdate(
    gameId: delta.gameId,
    pgn: delta.isDirectCorrection ? null : current?.pgn,
    fen: delta.fen ?? current?.fen,
    lastMove:
        delta.clearLastMove ? null : (delta.lastMove ?? current?.lastMove),
    lastMoveTime:
        delta.clearMoveTime
            ? null
            : (delta.lastMoveTime ?? current?.lastMoveTime),
    lastClockWhite: delta.lastClockWhite ?? current?.lastClockWhite,
    lastClockBlack: delta.lastClockBlack ?? current?.lastClockBlack,
    status:
        keepFinishedStatus ? current.status : (delta.status ?? current?.status),
    players: delta.players ?? current?.players,
    isFullRow: false,
    isDirectStream: true,
    isDirectSnapshot: delta.isDirectSnapshot,
    isDirectCorrection: delta.isDirectCorrection,
    directPly: delta.directPly ?? current?.directPly,
    clearLastMove: delta.clearLastMove,
    clearMoveTime: delta.clearMoveTime,
  );
}

/// Reconciles a Postgres Realtime row against the current retained row while
/// the direct stream may be ahead of the database.
@visibleForTesting
LiveGameUpdate mergeDbRowWithDirectUpdate({
  required LiveGameUpdate dbRow,
  required LiveGameUpdate? current,
  required bool directStreamAlive,
}) {
  if (!directStreamAlive || current == null || !current.isDirectStream) {
    return dbRow;
  }
  final curPly = _plyOfLiveUpdate(current);
  final dbPly = _plyOfLiveUpdate(dbRow);
  final dbTime = DateTime.tryParse(dbRow.lastMoveTime ?? '');
  final curTime = DateTime.tryParse(current.lastMoveTime ?? '');
  if (curPly != null && (dbPly == null || dbPly < curPly)) {
    return current;
  }
  if (curPly != null && dbPly == curPly) {
    final cmp = compareLiveTimestampsMs(dbTime, curTime);
    if (cmp != null && cmp < 0) return current;
    if (GameStatus.fromString(current.status).isFinished &&
        !GameStatus.fromString(dbRow.status).isFinished) {
      return LiveGameUpdate(
        gameId: current.gameId,
        pgn: dbRow.pgn ?? current.pgn,
        fen: current.fen ?? dbRow.fen,
        lastMove: current.lastMove ?? dbRow.lastMove,
        lastMoveTime: current.lastMoveTime ?? dbRow.lastMoveTime,
        lastClockWhite: current.lastClockWhite ?? dbRow.lastClockWhite,
        lastClockBlack: current.lastClockBlack ?? dbRow.lastClockBlack,
        status: current.status,
        players: dbRow.players ?? current.players,
        isFullRow: false,
        isDirectStream: true,
        directPly: curPly,
      );
    }
    return dbRow;
  }
  if (curPly != null &&
      dbPly != null &&
      dbPly > curPly &&
      current.isDirectCorrection) {
    final cmp = compareLiveTimestampsMs(dbTime, curTime);
    if (cmp != null && cmp <= 0) return current;
  }
  return dbRow;
}

typedef _DirectGameMeta = ({String roundId, String? tourId, int? boardNr});

final gameUpdatesBatchArrivalStreamProvider = AutoDisposeStreamProvider.family<
  LiveStreamArrival<Map<String, LiveGameUpdate>>,
  LiveGamesBatchKey
>((ref, key) {
  final repository = ref.read(gameStreamRepositoryProvider);
  final catchUp = ref.read(liveFeedCatchUpProvider).open;
  final hub = ref.read(directBroadcastStreamHubProvider);

  // Discover (roundId, tourId, boardNr) dynamically because `_ensureBaseGame`
  // seeds `baseGameProvider` in a microtask after the initial build.
  final knownMeta = <String, _DirectGameMeta>{};
  void Function()? onMetaChanged;
  void recordMeta(String gameId, GamesTourModel? game) {
    final roundId = (game?.roundId.trim().isNotEmpty ?? false)
        ? game!.roundId.trim()
        : (key.roundId?.trim() ?? '');
    if (roundId.isEmpty) return;
    final tourId = (game?.tourId.trim().isNotEmpty ?? false)
        ? game!.tourId.trim()
        : (key.tourId?.trim().isNotEmpty ?? false ? key.tourId!.trim() : null);
    final boardNr = game?.boardNr;
    final next = (roundId: roundId, tourId: tourId, boardNr: boardNr);
    if (knownMeta[gameId] == next) return;
    knownMeta[gameId] = next;
    onMetaChanged?.call();
  }

  for (final gameId in key.gameIds) {
    ref.listen<GamesTourModel?>(
      baseGameProvider(gameId),
      (_, game) => recordMeta(gameId, game),
      fireImmediately: true,
    );
  }

  Stream<Map<String, LiveGameUpdate>> createSupabaseSource() {
    final roundId = key.roundId?.trim();
    if (roundId != null && roundId.isNotEmpty) {
      return repository.subscribeToLiveGameUpdatesForRound(roundId);
    }
    final tourId = key.tourId?.trim();
    if (tourId != null && tourId.isNotEmpty) {
      return repository.subscribeToLiveGameUpdatesForTour(tourId);
    }
    return repository.subscribeToLiveGameUpdatesBatch(key.gameIds);
  }

  return _lifecycleRetainedArrivalStream(
    ref: ref,
    initialValue: const <String, LiveGameUpdate>{},
    openCatchUp: catchUp,
    createSource: () {
      var mergedRows = <String, LiveGameUpdate>{};
      final roundSubs = <String, DirectRoundSubscription>{};
      StreamSubscription<Map<String, LiveGameUpdate>>? supabaseSub;
      late final StreamController<Map<String, LiveGameUpdate>> controller;
      var closed = false;

      void syncDirectSubscriptions() {
        if (closed) return;
        final byRound =
            <String, ({String? tourId, Set<int> boards, Set<String> gameIds})>{};
        for (final entry in knownMeta.entries) {
          final meta = entry.value;
          final boardNr = meta.boardNr;
          // Games missing boardNr remain on Supabase only.
          if (boardNr == null || boardNr <= 0) continue;
          final existing = byRound[meta.roundId];
          if (existing == null) {
            byRound[meta.roundId] = (
              tourId: meta.tourId,
              boards: <int>{boardNr},
              gameIds: <String>{entry.key},
            );
          } else {
            existing.boards.add(boardNr);
            existing.gameIds.add(entry.key);
          }
        }
        for (final entry in byRound.entries) {
          final sub = roundSubs[entry.key];
          if (sub != null) {
            sub.updateViewport(entry.value.boards, entry.value.gameIds);
          } else {
            roundSubs[entry.key] = hub.subscribeRound(
              roundId: entry.key,
              tourId: entry.value.tourId,
              boardNrs: entry.value.boards,
              gameIds: entry.value.gameIds,
              onDelta: (delta) {
                if (closed || !key.contains(delta.gameId)) return;
                mergedRows = <String, LiveGameUpdate>{
                  ...mergedRows,
                  delta.gameId: mergeDirectDeltaOntoRow(
                    delta: delta,
                    current: mergedRows[delta.gameId],
                  ),
                };
                if (!controller.isClosed) {
                  controller.add(
                    Map<String, LiveGameUpdate>.unmodifiable(mergedRows),
                  );
                }
              },
            );
          }
        }
        final removedRounds = roundSubs.keys
            .where((id) => !byRound.containsKey(id))
            .toList(growable: false);
        for (final id in removedRounds) {
          roundSubs.remove(id)?.cancel();
        }
      }

      void tearDown() {
        if (closed) return;
        closed = true;
        if (identical(onMetaChanged, syncDirectSubscriptions)) {
          onMetaChanged = null;
        }
        final subs = roundSubs.values.toList(growable: false);
        roundSubs.clear();
        for (final sub in subs) {
          sub.cancel();
        }
        final dbSub = supabaseSub;
        supabaseSub = null;
        unawaited(dbSub?.cancel());
      }

      controller = StreamController<Map<String, LiveGameUpdate>>(
        onListen: () {
          onMetaChanged = syncDirectSubscriptions;
          syncDirectSubscriptions();
          supabaseSub = createSupabaseSource().listen(
            (dbRows) {
              if (closed) return;
              final nextMerged = <String, LiveGameUpdate>{};
              for (final entry in dbRows.entries) {
                nextMerged[entry.key] = mergeDbRowWithDirectUpdate(
                  dbRow: entry.value,
                  current: mergedRows[entry.key],
                  directStreamAlive: hub.isGameStreamAlive(entry.key),
                );
              }
              for (final entry in mergedRows.entries) {
                if (!nextMerged.containsKey(entry.key) &&
                    entry.value.isDirectStream &&
                    hub.isGameStreamAlive(entry.key)) {
                  nextMerged[entry.key] = entry.value;
                }
              }
              mergedRows = nextMerged;
              if (!controller.isClosed) {
                controller.add(
                  Map<String, LiveGameUpdate>.unmodifiable(mergedRows),
                );
              }
            },
            onError: (Object error, StackTrace stackTrace) {
              if (!closed && !controller.isClosed) {
                controller.addError(error, stackTrace);
              }
            },
            onDone: () {
              if (!closed && !controller.isClosed) {
                unawaited(controller.close());
              }
            },
          );
        },
        onCancel: tearDown,
      );
      return controller.stream;
    },
  );
});

final gameUpdatesBatchStreamProvider = AutoDisposeStreamProvider.family<
  Map<String, LiveGameUpdate>,
  LiveGamesBatchKey
>((ref, key) {
  final controller = StreamController<Map<String, LiveGameUpdate>>();
  ref.onDispose(controller.close);
  for (final gameId in key.gameIds) {
    ref.watch(liveGameOnScreenProvider(gameId));
  }
  ref.listen<AsyncValue<LiveStreamArrival<Map<String, LiveGameUpdate>>>>(
    gameUpdatesBatchArrivalStreamProvider(key),
    (_, next) => next.when(
      data: (arrival) => controller.add(arrival.value),
      error: controller.addError,
      loading: () {},
    ),
    fireImmediately: true,
  );
  return controller.stream;
});

Stream<LiveStreamArrival<T>> _lifecycleRetainedArrivalStream<T>({
  required Ref ref,
  required T initialValue,
  required Stream<T> Function() createSource,
  LiveFeedListener<T> Function(void Function(T) repair)? openCatchUp,
}) {
  final controller = StreamController<LiveStreamArrival<T>>();
  StreamSubscription<T>? remoteSubscription;
  Timer? reconnectTimer;
  var activityEpoch = 0;
  var sourceGeneration = 0;
  var sessionEpoch = 0;
  var reconnectAttempt = 0;
  var disposed = false;
  var lifecycleActive = ref.read(liveGameStreamingLifecycleProvider);

  const reconnectDelays = <Duration>[
    Duration(milliseconds: 250),
    Duration(seconds: 1),
    Duration(seconds: 3),
  ];
  // Longer than a Realtime join's own 10 s timeout, so a join that never
  // answers does not count as a working connection.
  const stableConnectionWindow = Duration(seconds: 30);

  final catchUp = openCatchUp?.call((rows) {
    if (disposed || !lifecycleActive) return;
    controller.add(
      LiveStreamArrival<T>(
        value: rows,
        sessionEpoch: sessionEpoch,
        sequence: 0,
        isFallback: false,
      ),
    );
  });
  catchUp?.active = lifecycleActive;

  late void Function(int epoch) startRemoteSynchronously;

  void scheduleReconnect(int epoch) {
    if (disposed || !lifecycleActive || epoch != activityEpoch) return;
    reconnectTimer?.cancel();
    // Quick at first, then the shared growing, randomised waits, so an
    // outage is not met by every board on every tab each ten seconds.
    final delay =
        reconnectAttempt < reconnectDelays.length
            ? reconnectDelays[reconnectAttempt]
            : liveRetryDelay(reconnectAttempt - 1);
    reconnectAttempt++;
    reconnectTimer = Timer(delay, () {
      reconnectTimer = null;
      if (disposed || !lifecycleActive || epoch != activityEpoch) return;
      startRemoteSynchronously(epoch);
    });
  }

  void endSourceAndReconnect(
    int epoch,
    int generation, {
    required bool cancelSource,
    required DateTime startedAt,
  }) {
    if (disposed ||
        !lifecycleActive ||
        epoch != activityEpoch ||
        generation != sourceGeneration) {
      return;
    }
    if (DateTime.now().difference(startedAt) >= stableConnectionWindow) {
      reconnectAttempt = 0;
    }
    sourceGeneration++;
    final previous = remoteSubscription;
    remoteSubscription = null;
    if (cancelSource) unawaited(previous?.cancel());
    scheduleReconnect(epoch);
  }

  startRemoteSynchronously = (int epoch) {
    if (disposed || !lifecycleActive || epoch != activityEpoch) return;
    reconnectTimer?.cancel();
    reconnectTimer = null;
    final generation = ++sourceGeneration;
    final currentSessionEpoch = ++sessionEpoch;
    final startedAt = DateTime.now();
    catchUp?.active = true;
    var sequence = 0;
    try {
      final subscription = createSource().listen(
        (value) {
          if (!disposed &&
              lifecycleActive &&
              epoch == activityEpoch &&
              generation == sourceGeneration) {
            controller.add(
              LiveStreamArrival<T>(
                value: catchUp?.heard(value) ?? value,
                sessionEpoch: currentSessionEpoch,
                sequence: ++sequence,
                isFallback: false,
              ),
            );
          }
        },
        onError: (Object error, StackTrace stackTrace) {
          if (!disposed &&
              lifecycleActive &&
              epoch == activityEpoch &&
              generation == sourceGeneration) {
            controller.addError(error, stackTrace);
            endSourceAndReconnect(
              epoch,
              generation,
              cancelSource: true,
              startedAt: startedAt,
            );
          }
        },
        onDone:
            () => endSourceAndReconnect(
              epoch,
              generation,
              cancelSource: false,
              startedAt: startedAt,
            ),
      );
      if (!disposed &&
          lifecycleActive &&
          epoch == activityEpoch &&
          generation == sourceGeneration) {
        remoteSubscription = subscription;
      } else {
        unawaited(subscription.cancel());
      }
    } catch (error, stackTrace) {
      if (!disposed &&
          lifecycleActive &&
          epoch == activityEpoch &&
          generation == sourceGeneration) {
        controller.addError(error, stackTrace);
        endSourceAndReconnect(
          epoch,
          generation,
          cancelSource: true,
          startedAt: startedAt,
        );
      }
    }
  };

  Future<void> setLifecycleActive(bool active) async {
    lifecycleActive = active;
    catchUp?.active = active;
    final epoch = ++activityEpoch;
    reconnectTimer?.cancel();
    reconnectTimer = null;
    sourceGeneration++;
    final previous = remoteSubscription;
    remoteSubscription = null;
    await previous?.cancel();
    if (!active || disposed || epoch != activityEpoch) return;
    reconnectAttempt = 0;
    startRemoteSynchronously(epoch);
  }

  controller.add(
    LiveStreamArrival<T>(
      value: initialValue,
      sessionEpoch: activityEpoch,
      sequence: 0,
      isFallback: true,
    ),
  );
  if (lifecycleActive) {
    startRemoteSynchronously(activityEpoch);
  }
  ref.listen<bool>(liveGameStreamingLifecycleProvider, (previous, next) {
    if (previous == next) return;
    unawaited(setLifecycleActive(next));
  });
  ref.onDispose(() {
    disposed = true;
    lifecycleActive = false;
    catchUp?.close();
    activityEpoch++;
    sourceGeneration++;
    reconnectTimer?.cancel();
    reconnectTimer = null;
    final previous = remoteSubscription;
    remoteSubscription = null;
    unawaited(previous?.cancel());
    unawaited(controller.close());
  });
  return controller.stream;
}

/// Publishes one harmless fallback, then retains the most recent live value
/// while the app is paused or detached.
///
/// Besides making consumers deterministic while Supabase performs its first
/// select, this matters for disposal: Riverpod 2 keeps a still-loading
/// `StreamProvider.future` subscription alive until it receives a value. By
/// emitting first, an auto-disposed hidden Board tab can cancel the remote
/// subscription even when that initial network request is stalled. Lifecycle
/// changes cancel/recreate only the remote subscription; they do not rebuild
/// this provider with `null`/`{}` and temporarily erase the last accurate row.
Stream<T> _lifecycleRetainedStream<T>({
  required Ref ref,
  required T initialValue,
  required Stream<T> Function() createSource,
}) {
  final controller = StreamController<T>();
  StreamSubscription<T>? remoteSubscription;
  Timer? reconnectTimer;
  var activityEpoch = 0;
  var sourceGeneration = 0;
  var reconnectAttempt = 0;
  var disposed = false;
  var lifecycleActive = ref.read(liveGameStreamingLifecycleProvider);

  const reconnectDelays = <Duration>[
    Duration(milliseconds: 250),
    Duration(seconds: 1),
    Duration(seconds: 3),
  ];
  // Longer than a Realtime join's own 10 s timeout, so a join that never
  // answers does not count as a working connection.
  const stableConnectionWindow = Duration(seconds: 30);

  late void Function(int epoch) startRemoteSynchronously;

  void scheduleReconnect(int epoch) {
    if (disposed || !lifecycleActive || epoch != activityEpoch) return;
    reconnectTimer?.cancel();
    // Quick at first, then the shared growing, randomised waits, so an
    // outage is not met by every board on every tab each ten seconds.
    final delay =
        reconnectAttempt < reconnectDelays.length
            ? reconnectDelays[reconnectAttempt]
            : liveRetryDelay(reconnectAttempt - 1);
    reconnectAttempt++;
    reconnectTimer = Timer(delay, () {
      reconnectTimer = null;
      if (disposed || !lifecycleActive || epoch != activityEpoch) return;
      startRemoteSynchronously(epoch);
    });
  }

  void endSourceAndReconnect(
    int epoch,
    int generation, {
    required bool cancelSource,
    required DateTime startedAt,
  }) {
    if (disposed ||
        !lifecycleActive ||
        epoch != activityEpoch ||
        generation != sourceGeneration) {
      return;
    }
    if (DateTime.now().difference(startedAt) >= stableConnectionWindow) {
      reconnectAttempt = 0;
    }
    sourceGeneration++;
    final previous = remoteSubscription;
    remoteSubscription = null;
    if (cancelSource) unawaited(previous?.cancel());
    scheduleReconnect(epoch);
  }

  startRemoteSynchronously = (int epoch) {
    if (disposed || !lifecycleActive || epoch != activityEpoch) return;
    reconnectTimer?.cancel();
    reconnectTimer = null;
    final generation = ++sourceGeneration;
    final startedAt = DateTime.now();
    try {
      final subscription = createSource().listen(
        (value) {
          if (!disposed &&
              lifecycleActive &&
              epoch == activityEpoch &&
              generation == sourceGeneration) {
            controller.add(value);
          }
        },
        onError: (Object error, StackTrace stackTrace) {
          if (!disposed &&
              lifecycleActive &&
              epoch == activityEpoch &&
              generation == sourceGeneration) {
            controller.addError(error, stackTrace);
            endSourceAndReconnect(
              epoch,
              generation,
              cancelSource: true,
              startedAt: startedAt,
            );
          }
        },
        onDone:
            () => endSourceAndReconnect(
              epoch,
              generation,
              cancelSource: false,
              startedAt: startedAt,
            ),
      );
      if (!disposed &&
          lifecycleActive &&
          epoch == activityEpoch &&
          generation == sourceGeneration) {
        remoteSubscription = subscription;
      } else {
        unawaited(subscription.cancel());
      }
    } catch (error, stackTrace) {
      if (!disposed &&
          lifecycleActive &&
          epoch == activityEpoch &&
          generation == sourceGeneration) {
        controller.addError(error, stackTrace);
        endSourceAndReconnect(
          epoch,
          generation,
          cancelSource: true,
          startedAt: startedAt,
        );
      }
    }
  };

  Future<void> setLifecycleActive(bool active) async {
    lifecycleActive = active;
    final epoch = ++activityEpoch;
    reconnectTimer?.cancel();
    reconnectTimer = null;
    sourceGeneration++;
    final previous = remoteSubscription;
    remoteSubscription = null;
    // Calling cancel happens before the first await, so a pause tears down the
    // Supabase channel synchronously even when its cleanup future completes
    // later. The epoch rejects any event already queued by the old channel.
    await previous?.cancel();
    if (!active || disposed || epoch != activityEpoch) return;
    reconnectAttempt = 0;
    startRemoteSynchronously(epoch);
  }

  controller.add(initialValue);
  if (lifecycleActive) {
    startRemoteSynchronously(activityEpoch);
  }
  ref.listen<bool>(liveGameStreamingLifecycleProvider, (previous, next) {
    if (previous == next) return;
    unawaited(setLifecycleActive(next));
  });
  ref.onDispose(() {
    disposed = true;
    lifecycleActive = false;
    activityEpoch++;
    sourceGeneration++;
    reconnectTimer?.cancel();
    reconnectTimer = null;
    final previous = remoteSubscription;
    remoteSubscription = null;
    unawaited(previous?.cancel());
    unawaited(controller.close());
  });
  return controller.stream;
}
