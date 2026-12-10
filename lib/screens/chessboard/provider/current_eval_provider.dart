import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:chessever/providers/engine_settings_provider.dart';
import 'package:chessever/repository/lichess/cloud_eval/cloud_eval.dart';
import 'package:chessever/repository/eval/server_eval.dart';
import 'package:chessever/repository/local_storage/local_eval/local_eval_cache.dart';
import 'package:chessever/repository/gamebase/gamebase_repository.dart';
import 'package:chessever/repository/supabase/game/game_repository.dart';

import 'package:chessever/repository/supabase/evals/persist_cloud_eval.dart';
import 'package:chessever/utils/pgn_last_move_eval.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart'
    show FutureProvider, Provider, Ref;

import 'card_pgn_batcher.dart';
import 'stockfish_singleton.dart';

// REMOVED: _LichessRateLimitTracker - Lichess API removed, relying only on Stockfish
// REMOVED: lichess_eval_repository import - no longer used

/// Parameters for cascade eval with configurable multiPV and priority
class CascadeEvalParams {
  final String fen;
  final int multiPV;
  final bool
  isCurrentPosition; // Priority flag for user's currently viewed position

  const CascadeEvalParams({
    required this.fen,
    this.multiPV = 3,
    this.isCurrentPosition = false,
  });

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is CascadeEvalParams &&
          other.fen == fen &&
          other.multiPV == multiPV &&
          other.isCurrentPosition == isCurrentPosition;

  @override
  int get hashCode => Object.hash(fen, multiPV, isCurrentPosition);
}

const int _minPersistDepth = 20;
const int _minPersistFullMoves = 8;
const int _gameCardFallbackDepth = 12;
const int boardEvalSufficientDepth = 20;
const Duration _localEvalLookupTimeout = Duration(milliseconds: 120);
const Duration _gameCardEvalKeepAliveDuration = Duration(seconds: 4);

/// Per-card eval tracing is opt-in: a scrolling card grid produced >1,300
/// synchronous console writes per minute, which is real cost on the UI
/// thread in a debug build. Enable with -d CHESSEVER_EVAL_TRACE=true.
const bool _evalTraceEnabled = bool.fromEnvironment('CHESSEVER_EVAL_TRACE');

/// Per-position Stockfish source lines: debug builds (or the trace flag) only.
/// A release build otherwise formats and hands off a string for every search;
/// on the web Sentry kept each one as a breadcrumb.
const bool _evalJobTraceEnabled = kDebugMode || _evalTraceEnabled;

/// Closed by card surfaces while they are actively scrolling. WEB PARITY:
/// the web grid does no evaluation I/O for a card that is about to leave
/// the viewport, so a local-cache miss must not fan out to Gamebase here.
///
/// A read the gate turned away re-runs when it reopens (see
/// [gameCardEvalCacheOnlyProvider]), so cache-only consumers that never
/// switch to the Stockfish-fallback provider (tab chips, previews) do not
/// keep an empty eval from a scroll.
final ValueNotifier<bool> gameCardEvalScrollGateListenable =
    ValueNotifier<bool>(false);

bool get gameCardEvalScrollGate => gameCardEvalScrollGateListenable.value;
set gameCardEvalScrollGate(bool closed) =>
    gameCardEvalScrollGateListenable.value = closed;

/// Evaluations the games' own PGNs carry for the positions cards show, by FEN.
///
/// The analysis Worker writes `[%eval]` on every move of the finished games it
/// reports (most finished broadcast games), so a card can show that score
/// without asking the engine or the network. Cards fill this as they are built
/// ([rememberGameCardPgnEval]); both card providers read it first.
final Map<String, _GameCardPgnEval> _gameCardPgnEvals = {};
const int _gameCardPgnEvalCapacity = 2048;

class _GameCardPgnEval {
  const _GameCardPgnEval(this.pgnLength, this.eval);

  /// Length of the PGN [eval] was read from. A PGN grows when a report lands,
  /// so a new length is read again; the same length is not.
  final int pgnLength;
  final CloudEval? eval;
}

/// Finished games whose card row came without a PGN (a tournament list row
/// carries none), by the FEN the card shows. [gameCardEvalCacheOnlyProvider]
/// reads such a game's PGN once, on demand, for the eval it records.
final Map<String, String> _pgnlessFinishedCards = {};

/// Records the eval [pgn] gives for [fen], the position the card shows.
///
/// With no [pgn], [finishedGameId] names a finished game whose PGN may be
/// read later for it. Cheap to call on every build: a PGN already read for
/// this FEN is not read again until it changes length.
void rememberGameCardPgnEval({
  required String? fen,
  required String? pgn,
  String? finishedGameId,
}) {
  if (fen == null || fen.isEmpty) return;
  if (pgn == null || pgn.isEmpty) {
    if (finishedGameId != null &&
        finishedGameId.isNotEmpty &&
        !_gameCardPgnEvals.containsKey(fen)) {
      _pgnlessFinishedCards.remove(fen);
      _pgnlessFinishedCards[fen] = finishedGameId;
      _trimOldest(_pgnlessFinishedCards);
    }
    return;
  }
  _pgnlessFinishedCards.remove(fen);
  final known = _gameCardPgnEvals[fen];
  if (known != null && known.pgnLength == pgn.length) return;
  final eval = lastMoveEvalFromPgn(pgn: pgn, fen: fen) ?? known?.eval;
  _gameCardPgnEvals.remove(fen);
  _gameCardPgnEvals[fen] = _GameCardPgnEval(pgn.length, eval);
  _trimOldest(_gameCardPgnEvals);
}

void _trimOldest(Map<String, Object?> map) {
  while (map.length > _gameCardPgnEvalCapacity) {
    map.remove(map.keys.first);
  }
}

CloudEval? _gameCardPgnEval(String fen) => _gameCardPgnEvals[fen]?.eval;

/// The depth a PGN `[%eval]` counts for when sources compete (contract rule
/// for cards): the tag's own depth when it carries a deeper one, else 15 —
/// the depth the live report lane searches at.
CloudEval? _pgnEvalAtContractDepth(CloudEval? eval) {
  if (eval == null) return null;
  if (eval.depth >= 15) return eval;
  return CloudEval(
    fen: eval.fen,
    knodes: eval.knodes,
    depth: 15,
    pvs: eval.pvs,
    requestedMultiPv: eval.requestedMultiPv,
  );
}

/// [primary]'s lines at [primary]'s depth, topped up with [extras] whose
/// first move primary does not already show.
CloudEval _mergeCloudEvalLines({
  required CloudEval primary,
  required List<Pv> extras,
  required int desiredLines,
}) {
  final seenFirstMoves = <String>{};
  final pvs = <Pv>[];
  void offer(Pv pv) {
    if (pvs.length >= desiredLines) return;
    final moves = pv.moves.trim();
    if (moves.isEmpty) return;
    if (!seenFirstMoves.add(moves.split(RegExp(r'\s+')).first)) return;
    pvs.add(pv);
  }

  primary.pvs.forEach(offer);
  extras.forEach(offer);
  return CloudEval(
    fen: primary.fen,
    knodes: primary.knodes,
    depth: primary.depth,
    pvs: pvs,
    requestedMultiPv: desiredLines,
  );
}

/// One server read through the shared reader (gamebase, then Supabase server
/// rows), validated for board-style consumers.
Future<CloudEval?> _readServerEval(
  Ref ref,
  String fen, {
  required String sourceTag,
}) async {
  try {
    final eval = await ref.read(serverEvalReaderProvider).fetch(fen);
    if (eval != null && _isValidEvaluation(eval)) return eval;
  } catch (e) {
    debugPrint('⚠️ $sourceTag: server eval error: $e');
  }
  return null;
}

final _cardPgnBatcherProvider = Provider<CardPgnBatcher>((ref) {
  final batcher = CardPgnBatcher(
    fetch: GameRepository().getGamePgnsByIds,
    isHeld: () => gameCardEvalScrollGate,
  );
  ref.onDispose(batcher.dispose);
  return batcher;
});

/// What a finished game's PGN records for [fen], read for a card whose row
/// came without one. The score stays in memory only: the local eval cache
/// feeds boards, and a score with no line must not stand in for theirs.
Future<CloudEval?> _readFinishedCardPgnEval(Ref ref, String fen) async {
  final gameId = _pgnlessFinishedCards[fen];
  if (gameId == null) return null;
  final batcher = ref.read(_cardPgnBatcherProvider);
  ref.onDispose(() => batcher.release(gameId));
  try {
    final pgn = await batcher.request(gameId);
    _pgnlessFinishedCards.remove(fen);
    rememberGameCardPgnEval(fen: fen, pgn: pgn);
    return _gameCardPgnEval(fen);
  } catch (e) {
    // Left listed: the next card built for this position asks again.
    debugPrint('⚠️ gameCardScroll: PGN read failed for $gameId: $e');
    return null;
  }
}

/// Forgets every remembered PGN eval. Tests only.
@visibleForTesting
void resetGameCardPgnEvals() {
  _gameCardPgnEvals.clear();
  _pgnlessFinishedCards.clear();
}

void _keepGameCardEvalAliveBriefly(Ref ref) {
  final link = ref.keepAlive();
  final timer = Timer(_gameCardEvalKeepAliveDuration, link.close);
  ref.onDispose(timer.cancel);
}

bool _shouldPersistCloudEval(CloudEval eval) {
  return eval.meetsPersistenceThreshold(
    minDepth: _minPersistDepth,
    minFullMoves: _minPersistFullMoves,
  );
}

bool _shouldPersistGameCardEval(CloudEval eval) {
  return eval.depth >= _gameCardFallbackDepth && eval.pvs.isNotEmpty;
}

Future<CloudEval?> _readLocalEvalFast({
  required LocalEvalCache local,
  required String fen,
  required int multiPV,
  required String sourceTag,
  int minDepth = 0,
  bool acceptCpOnly = false,
}) async {
  try {
    final cached = await local
        .fetch(fen, multiPV: multiPV, minDepth: minDepth)
        .timeout(_localEvalLookupTimeout, onTimeout: () => null);
    if (cached != null &&
        _isValidEvaluation(cached, acceptCpOnly: acceptCpOnly)) {
      final fenParts = fen.split(' ');
      final sideToMove = fenParts.length >= 2 ? fenParts[1] : 'w';
      final cp = cached.pvs.isNotEmpty ? cached.pvs.first.cp : 0;
      if (_evalTraceEnabled) {
        debugPrint(
          "🔵 EVAL SOURCE ($sourceTag): LOCAL CACHE - fen=$fen, side=$sideToMove, cp=$cp",
        );
      }
      return cached;
    }
  } catch (e) {
    debugPrint('⚠️ $sourceTag: Local cache error: $e');
  }
  return null;
}

CloudEval _emptyCloudEval(String fen, {required int multiPV}) {
  return CloudEval(
    fen: fen,
    knodes: 0,
    depth: 0,
    pvs: const [],
    requestedMultiPv: multiPV,
  );
}

bool _isMatePv(Pv pv) {
  return pv.isMate || pv.mate != null || pv.cp.abs() >= 100000;
}

bool cloudEvalSkipsBoardStockfish(CloudEval eval) {
  if (eval.pvs.isEmpty) return false;
  // We must have actual moves to show in the UI; evaluation alone is not enough.
  if (eval.pvs.first.moves.trim().isEmpty) return false;
  return _isMatePv(eval.pvs.first) || eval.depth >= boardEvalSufficientDepth;
}

Future<CloudEval?> _readGamebaseEvalFast({
  required GamebaseRepository gamebase,
  required LocalEvalCache local,
  required PersistCloudEval persist,
  required String fen,
  required String sourceTag,
  bool acceptCpOnly = false,
}) async {
  try {
    final gamebaseEval = await gamebase
        .getEvalByFen(fen)
        .timeout(const Duration(milliseconds: 600), onTimeout: () => null);

    if (gamebaseEval != null &&
        _isValidEvaluation(gamebaseEval, acceptCpOnly: acceptCpOnly)) {
      final fenParts = fen.split(' ');
      final sideToMove = fenParts.length >= 2 ? fenParts[1] : 'w';
      final cp = gamebaseEval.pvs.isNotEmpty ? gamebaseEval.pvs.first.cp : 0;
      if (_evalTraceEnabled) {
        debugPrint(
          "💎 EVAL SOURCE ($sourceTag): GAMEBASE - fen=$fen, side=$sideToMove, cp=$cp, depth=${gamebaseEval.depth}",
        );
      }

      if (_shouldPersistCloudEval(gamebaseEval)) {
        // OPTIMIZATION: Save to local cache in background
        // Supabase persistence disabled as per user request
        unawaited(
          local
              .save(
                fen,
                gamebaseEval,
                multiPV:
                    gamebaseEval.requestedMultiPv ?? gamebaseEval.pvs.length,
              )
              .catchError((e) {
                debugPrint(
                  '⚠️ $sourceTag: Background local save failed for $fen: $e',
                );
              }),
        );
      } else {
        // Just local cache
        unawaited(
          local
              .save(
                fen,
                gamebaseEval,
                multiPV:
                    gamebaseEval.requestedMultiPv ?? gamebaseEval.pvs.length,
              )
              .catchError((_) => null),
        );
      }
      return gamebaseEval;
    }
  } catch (e) {
    debugPrint('⚠️ $sourceTag: Gamebase error: $e');
  }
  if (_evalTraceEnabled) {
    debugPrint("⚪️ EVAL SOURCE ($sourceTag): GAMEBASE MISS - fen=$fen");
  }
  return null;
}

/// 1. local → 2. Gamebase → 3. Supabase → 4. Stockfish
/// Uses autoDispose to cancel evaluations when switching games
final cascadeEvalProvider = FutureProvider.family.autoDispose<
  CloudEval,
  CascadeEvalParams
>((ref, params) async {
  final fen = params.fen;
  final multiPV = params.multiPV;
  final local = ref.watch(localEvalCacheProvider);

  if (fen.isEmpty) {
    return _emptyCloudEval(fen, multiPV: multiPV);
  }

  // 1️⃣  Local cache and the server race; the deeper row wins, so a shallow
  // cached search can no longer hide a deeper server row. A local row that
  // already stands on its own returns without waiting for the network.
  final cachedLocal = await _readLocalEvalFast(
    local: local,
    fen: fen,
    multiPV: multiPV,
    sourceTag: 'cascadeEval',
  );
  if (cachedLocal != null &&
      cachedLocal.depth >= boardEvalSufficientDepth &&
      cachedLocal.pvs.length >= multiPV) {
    return cachedLocal;
  }
  final serverEval = await _readServerEval(ref, fen, sourceTag: 'cascadeEval');
  final bestBeforeEngine = pickDeeperCloudEval(cachedLocal, serverEval);
  if (bestBeforeEngine != null &&
      serverEvalIsSufficient(bestBeforeEngine, desiredLines: multiPV)) {
    return bestBeforeEngine;
  }

  // 2️⃣  Supabase (DISABLED - using Gamebase + Stockfish only)
  /*
  try {
    final supabaseEval = await evalsRepo
        .fetchFromSupabase(fen, desiredMultiPv: multiPV)
        .timeout(const Duration(milliseconds: 600), onTimeout: () => null);
    if (supabaseEval != null) {
      final cloud = evalsRepo.evalsToCloudEval(fen, supabaseEval);
      if (_isValidEvaluation(cloud)) {
        final fenParts = fen.split(' ');
        final sideToMove = fenParts.length >= 2 ? fenParts[1] : 'w';
        final cp = cloud.pvs.isNotEmpty ? cloud.pvs.first.cp : 0;
        debugPrint(
          "🟡 EVAL SOURCE (cascadeEval): SUPABASE - fen=$fen, side=$sideToMove, cp=$cp",
        );
        if (_shouldPersistCloudEval(cloud)) {
          // OPTIMIZATION: Save to local cache in background (unawaited)
          unawaited(
            local
                .save(
                  fen,
                  cloud,
                  multiPV: cloud.requestedMultiPv ?? cloud.pvs.length,
                )
                .catchError((e) => null),
          );
        }
        return cloud;
      }
    }
  } catch (e) {
    debugPrint('⚠️ cascadeEval: Supabase error: $e');
  }
  */

  // 3️⃣  Stockfish (primary engine - Lichess removed)
  final engineSettingsValue = ref.read(engineSettingsProviderNew).value;
  final resolvedSettings = engineSettingsValue ?? const EngineSettings();

  // Clamp stockfish MultiPV to user preference and request (1-5)
  final settingsMultiPv = resolvedSettings.multiPvForStockfish();
  final resolvedMultiPv =
      multiPV <= settingsMultiPv ? multiPV : settingsMultiPv;

  final searchDuration = resolvedSettings.searchDurationFor(
    EngineComponent.cascadeEval,
  );
  var maxDepthSetting = resolvedSettings.maxDepthFor(
    EngineComponent.cascadeEval,
  );
  if (maxDepthSetting < 1) {
    maxDepthSetting = 1;
  } else if (maxDepthSetting > 99) {
    maxDepthSetting = 99;
  }

  try {
    if (_evalJobTraceEnabled) {
      debugPrint(
        '⚡ cascadeEval: Using Stockfish (depth=$maxDepthSetting, multiPV=$resolvedMultiPv, duration=${searchDuration?.inSeconds}s) for $fen',
      );
    }
    final sfEval = await StockfishSingleton().evaluatePosition(
      fen,
      depth: maxDepthSetting,
      maxDepth: maxDepthSetting,
      multiPV: resolvedMultiPv,
      searchDuration: searchDuration,
      isCurrentPosition: params.isCurrentPosition,
    );

    // Handle cancelled/empty results gracefully - don't throw, return empty
    if (sfEval.pvs.isEmpty || sfEval.pvs.first.moves.isEmpty) {
      if (_evalJobTraceEnabled) {
        debugPrint(
          '⚠️ cascadeEval: Stockfish returned empty result for $fen (likely cancelled)',
        );
      }
      return _emptyCloudEval(fen, multiPV: resolvedMultiPv);
    }

    final cloudFromSf = CloudEval(
      fen: fen,
      knodes: sfEval.knodes,
      depth: sfEval.depth,
      pvs: sfEval.pvs,
      requestedMultiPv: resolvedMultiPv,
    );

    final fenParts = fen.split(' ');
    final sideToMove = fenParts.length >= 2 ? fenParts[1] : 'w';
    final cp = cloudFromSf.pvs.isNotEmpty ? cloudFromSf.pvs.first.cp : 0;
    if (_evalJobTraceEnabled) {
      debugPrint(
        "🟢 EVAL SOURCE (cascadeEval): STOCKFISH (depth=${cloudFromSf.depth}) - fen=$fen, side=$sideToMove, cp=$cp",
      );
    }

    if (_shouldPersistCloudEval(cloudFromSf)) {
      // Persist Stockfish result asynchronously for future reuse
      // Supabase persistence disabled as per user request
      unawaited(
        local
            .save(
              fen,
              cloudFromSf,
              multiPV: cloudFromSf.requestedMultiPv ?? cloudFromSf.pvs.length,
            )
            .catchError((error) {
              debugPrint(
                '⚠️ cascadeEval: Background local save failed for $fen: $error',
              );
            }),
      );
    }

    // Deepest wins over the engine too: a shallower local search never
    // replaces the server/cache reading; it only adds lines it lacks.
    if (bestBeforeEngine != null &&
        cloudFromSf.depth <= bestBeforeEngine.depth) {
      return _mergeCloudEvalLines(
        primary: bestBeforeEngine,
        extras: cloudFromSf.pvs,
        desiredLines: resolvedMultiPv,
      );
    }
    return cloudFromSf;
  } catch (engineError, engineStack) {
    debugPrint('❌ cascadeEval: Stockfish failed for $fen: $engineError');
    debugPrint(engineStack.toString());
    // Return empty result instead of throwing - prevents UI errors on rapid navigation
    return _emptyCloudEval(fen, multiPV: resolvedMultiPv);
  }
});

/// Helper function to validate if an evaluation makes sense.
///
/// Board PV surfaces need principal-variation moves. Game-card eval bars only
/// need the numeric cp/mate score, so they can use cp-only Gamebase rows.
bool _isValidEvaluation(CloudEval cloud, {bool acceptCpOnly = false}) {
  if (cloud.pvs.isEmpty) return false;

  final firstPv = cloud.pvs.first;

  // Accept mate scores (high cp values >= 100000 are mate scores)
  if (firstPv.cp.abs() >= 100000) {
    return true;
  }

  // Accept any evaluation with moves (including 0.0 - balanced positions are valid)
  if (firstPv.moves.isNotEmpty) return true;

  if (acceptCpOnly && (cloud.depth > 0 || cloud.knodes > 0)) {
    return true;
  }

  return false;
}

/// SEQUENTIAL cache-only cascade: local → Gamebase → Supabase.
/// Used for board evaluation - Stockfish is managed by the board notifier.
/// Uses autoDispose to cancel evaluations when switching games
final cascadeEvalProviderForBoard = FutureProvider.family.autoDispose<
  CloudEval,
  CascadeEvalParams
>((ref, params) async {
  final fen = params.fen;
  final multiPV = params.multiPV;
  final local = ref.watch(localEvalCacheProvider);

  if (fen.isEmpty) {
    return _emptyCloudEval(fen, multiPV: multiPV);
  }

  // 1️⃣ Local cache and the server race; the deeper row wins (see
  // cascadeEvalProvider). A local row deep enough to stand on its own
  // returns without the network wait.
  final cachedLocal = await _readLocalEvalFast(
    local: local,
    fen: fen,
    multiPV: multiPV,
    sourceTag: 'board',
  );
  if (cachedLocal != null &&
      cachedLocal.depth >= boardEvalSufficientDepth &&
      cachedLocal.pvs.length >= multiPV) {
    return cachedLocal;
  }
  final serverEval = await _readServerEval(ref, fen, sourceTag: 'board');
  final best = pickDeeperCloudEval(cachedLocal, serverEval);
  if (best != null) {
    return best;
  }

  // 2️⃣ Query Supabase (DISABLED - using Gamebase + Stockfish only)
  /*
  try {
    final supabaseEval = await evalsRepo
        .fetchFromSupabase(fen, desiredMultiPv: multiPV)
        .timeout(const Duration(milliseconds: 600), onTimeout: () => null);
    if (supabaseEval != null) {
      final cloud = evalsRepo.evalsToCloudEval(fen, supabaseEval);
      if (_isValidEvaluation(cloud)) {
        final fenParts = fen.split(' ');
        final sideToMove = fenParts.length >= 2 ? fenParts[1] : 'w';
        final cp = cloud.pvs.isNotEmpty ? cloud.pvs.first.cp : 0;
        debugPrint(
          "🟡 EVAL SOURCE (board): SUPABASE - fen=$fen, side=$sideToMove, cp=$cp",
        );
        // Background save to local cache when meaningful
        if (_shouldPersistCloudEval(cloud)) {
          unawaited(
            local
                .save(
                  fen,
                  cloud,
                  multiPV: cloud.requestedMultiPv ?? cloud.pvs.length,
                )
                .catchError((e) => null),
          );
        }
        return cloud;
      }
    }
  } catch (e) {
    debugPrint('⚠️ cascadeEvalForBoard: Supabase error: $e');
  }
  */

  // 3️⃣ Return empty - Stockfish is managed by board notifier directly
  // This provider is for quick cache/Supabase lookups only
  // The board notifier handles Stockfish evaluation separately to avoid duplicate jobs
  if (_evalJobTraceEnabled) {
    debugPrint(
      '⚠️ cascadeEvalForBoard: No cached eval for $fen, board notifier will use Stockfish',
    );
  }
  return _emptyCloudEval(fen, multiPV: multiPV);
});

// REMOVED: All background upgrade functions
//
// The progressive depth ladder and background upgrades were causing:
// - Multiple Stockfish instances running simultaneously
// - Evaluation gauge showing different depth than PV cards
// - Stockfish singleton being used incorrectly
//
// New approach: PROGRESSIVE DEEPENING (depth 12→50)
// - Stockfish naturally progresses: 1→2→3→...→12→13→14→...→50
// - UI displays results starting from depth 12 (via minReportDepth guard)
// - Each depth update (~0.1s intervals) triggers real-time UI refresh
// - onDepthUpdate callback in board provider fires at each depth level
// - PV cards and eval bar update simultaneously as depth increases
// - Priority: Show depth 12 FAST, then continuously improve to 50

/// Evaluation provider for game cards and FEN previews.
/// The game's own PGN eval (depth counts as 15), the local cache, (a finished
/// game whose row came without its PGN) that PGN and Gamebase race; the
/// deeper row wins. Falls back to low-priority local Stockfish only when
/// none has a score, so a live game the server is writing never starts an
/// engine.
///
/// The analysis Worker writes `[%eval]` on every move of the games it
/// reports, so the engine is left for the few positions nothing has scored.
final gameCardEvalWithStockfishFallbackProvider = FutureProvider.family.autoDispose<
  CloudEval,
  String // FEN string
>((ref, fen) async {
  _keepGameCardEvalAliveBriefly(ref);
  final local = ref.watch(localEvalCacheProvider);
  final persist = ref.watch(persistCloudEvalProvider);
  final gamebase = ref.read(gamebaseRepositoryProvider);

  if (fen.isEmpty) {
    return _emptyCloudEval(fen, multiPV: 1);
  }

  const multiPV = 1;

  // PGN (depth counts as 15), local cache and Gamebase race; the deeper row
  // wins. While any of them has a score the engine never starts — a live
  // game the server is writing is never handed to local Stockfish.
  final fromPgn = _pgnEvalAtContractDepth(_gameCardPgnEval(fen));
  final localFuture = _readLocalEvalFast(
    local: local,
    fen: fen,
    multiPV: multiPV,
    sourceTag: 'gameCard',
    acceptCpOnly: true,
  );
  final serverFuture = _readGamebaseEvalFast(
    gamebase: gamebase,
    local: local,
    persist: persist,
    fen: fen,
    sourceTag: 'gameCard',
    acceptCpOnly: true,
  );
  final cachedLocal = await localFuture;
  var best = pickDeeperCloudEval(fromPgn, cachedLocal);
  if (best == null) {
    // A finished game whose row came without its PGN: its PGN almost always
    // records the score, so read it (after the list stops scrolling) long
    // before the engine.
    best = _pgnEvalAtContractDepth(await _readFinishedCardPgnEval(ref, fen));
  }
  best = pickDeeperCloudEval(best, await serverFuture);
  if (best != null) {
    return best;
  }

  // Supabase lookup (DISABLED - using Gamebase + Stockfish only)
  /*
  try {
    final supabaseEval = await evalsRepo
        .fetchFromSupabase(fen, desiredMultiPv: multiPV)
        .timeout(const Duration(milliseconds: 600), onTimeout: () => null);
    if (supabaseEval != null) {
      final cloud = evalsRepo.evalsToCloudEval(fen, supabaseEval);
      if (_isValidEvaluation(cloud)) {
        final fenParts = fen.split(' ');
        final sideToMove = fenParts.length >= 2 ? fenParts[1] : 'w';
        final cp = cloud.pvs.isNotEmpty ? cloud.pvs.first.cp : 0;
        debugPrint(
          "🟡 EVAL SOURCE (gameCard): SUPABASE - fen=$fen, side=$sideToMove, cp=$cp, depth=${cloud.depth}",
        );
        unawaited(
          local
              .save(
                fen,
                cloud,
                multiPV: cloud.requestedMultiPv ?? cloud.pvs.length,
              )
              .catchError((_) => null),
        );
        return cloud;
      }
    }
  } catch (e) {
    debugPrint('⚠️ gameCardEval: Supabase error for $fen: $e');
  }
  */

  try {
    final sfEval = await StockfishSingleton().evaluatePosition(
      fen,
      depth: _gameCardFallbackDepth,
      multiPV: multiPV,
      isCurrentPosition: false,
      allowCache: true,
    );

    if (sfEval.pvs.isEmpty || sfEval.pvs.first.moves.isEmpty) {
      if (_evalTraceEnabled) {
        debugPrint('⚠️ gameCardEval: Stockfish returned empty result for $fen');
      }
      return _emptyCloudEval(fen, multiPV: multiPV);
    }

    final cloudFromSf = CloudEval(
      fen: fen,
      knodes: sfEval.knodes,
      depth: sfEval.depth,
      pvs: sfEval.pvs,
      requestedMultiPv: multiPV,
    );

    final fenParts = fen.split(' ');
    final sideToMove = fenParts.length >= 2 ? fenParts[1] : 'w';
    final cp = cloudFromSf.pvs.isNotEmpty ? cloudFromSf.pvs.first.cp : 0;
    if (_evalTraceEnabled) {
      debugPrint(
        "🟢 EVAL SOURCE (gameCard): STOCKFISH - fen=$fen, side=$sideToMove, cp=$cp, depth=${cloudFromSf.depth}",
      );
    }

    if (_shouldPersistGameCardEval(cloudFromSf)) {
      // Supabase persistence disabled as per user request
      unawaited(
        local
            .save(
              fen,
              cloudFromSf,
              multiPV: cloudFromSf.requestedMultiPv ?? cloudFromSf.pvs.length,
            )
            .catchError((error) {
              debugPrint(
                '⚠️ gameCardEval: Background local save failed for $fen: $error',
              );
            }),
      );
    }

    return cloudFromSf;
  } catch (e) {
    if (_evalTraceEnabled) {
      debugPrint('⚠️ gameCardEval: Stockfish error for $fen: $e');
    }
    return _emptyCloudEval(fen, multiPV: multiPV);
  }
});

/// Cache/server-only evaluation provider for scroll surfaces.
///
/// This intentionally avoids starting Stockfish while a feed is actively
/// scrolling. Callers can switch back to [gameCardEvalWithStockfishFallbackProvider]
/// as soon as scrolling settles, preserving eval quality without competing with
/// frame rendering during a fling.
final gameCardEvalCacheOnlyProvider = FutureProvider.family
    .autoDispose<CloudEval, String>((ref, fen) async {
      _keepGameCardEvalAliveBriefly(ref);
      if (fen.isEmpty) {
        return _emptyCloudEval(fen, multiPV: 1);
      }

      var gated = false;
      final cached = await _readGameCardCacheOrRemoteEval(
        ref: ref,
        fen: fen,
        sourceTag: 'gameCardScroll',
        onGated: () => gated = true,
      );
      if (cached == null && gated) {
        rerunWhenGameCardEvalScrollGateOpens(ref);
      }
      return cached ?? _emptyCloudEval(fen, multiPV: 1);
    });

/// Re-runs [ref]'s provider once the scroll gate reopens, so a remote read
/// skipped mid-scroll happens after the list settles.
@visibleForTesting
void rerunWhenGameCardEvalScrollGateOpens(Ref ref) {
  var active = true;
  void listener() {
    if (!active || gameCardEvalScrollGate) return;
    active = false;
    gameCardEvalScrollGateListenable.removeListener(listener);
    ref.invalidateSelf();
  }

  ref.onDispose(() {
    if (!active) return;
    active = false;
    gameCardEvalScrollGateListenable.removeListener(listener);
  });
  gameCardEvalScrollGateListenable.addListener(listener);
  // The gate may have reopened while the local read was in flight. Check on
  // the next event, after this run has published its result.
  Future<void>(listener);
}

Future<CloudEval?> _readGameCardCacheOrRemoteEval({
  required Ref ref,
  required String fen,
  required String sourceTag,
  VoidCallback? onGated,
}) async {
  const multiPV = 1;
  final local = ref.watch(localEvalCacheProvider);
  final persist = ref.watch(persistCloudEvalProvider);
  final gamebase = ref.read(gamebaseRepositoryProvider);

  // PGN (depth counts as 15) and the local cache race first; the deeper
  // row wins, so a shallow cached search cannot hide a deeper PGN score.
  final fromPgn = _pgnEvalAtContractDepth(_gameCardPgnEval(fen));
  final cachedLocal = await _readLocalEvalFast(
    local: local,
    fen: fen,
    multiPV: multiPV,
    sourceTag: sourceTag,
    acceptCpOnly: true,
  );
  var best = pickDeeperCloudEval(fromPgn, cachedLocal);

  if (best == null) {
    // A finished game whose row came without its PGN: read the PGN (it waits
    // for the list to stop scrolling) before asking Gamebase, which rarely
    // holds broadcast positions.
    best = _pgnEvalAtContractDepth(await _readFinishedCardPgnEval(ref, fen));
  }

  if (gameCardEvalScrollGate) {
    onGated?.call();
    return best;
  }
  final serverEval = await _readGamebaseEvalFast(
    gamebase: gamebase,
    local: local,
    persist: persist,
    fen: fen,
    sourceTag: sourceTag,
    acceptCpOnly: true,
  );
  return pickDeeperCloudEval(best, serverEval);
}
