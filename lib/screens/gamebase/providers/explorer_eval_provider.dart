import 'package:chessever/repository/gamebase/gamebase_repository.dart';
import 'dart:async';

import 'package:dartchess/dartchess.dart';
import 'package:flutter/foundation.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';

import 'package:chessever/providers/engine_settings_provider.dart';
import 'package:chessever/repository/lichess/cloud_eval/cloud_eval.dart';
import 'package:chessever/repository/local_storage/local_eval/local_eval_cache.dart';
import 'package:chessever/repository/supabase/evals/persist_cloud_eval.dart';
import 'package:chessever/screens/chessboard/provider/stockfish_singleton.dart';

final RegExp _whitespace = RegExp(r'\s+');

class ExplorerPvLine {
  ExplorerPvLine({
    this.evaluation,
    this.mate,
    List<String> sanMoves = const [],
    this.uciMoves = const [],
  }) : _sanMoves = sanMoves,
       _sanBaseFen = null;

  /// An engine or Gamebase line. Its SAN is worked out from [baseFen] the
  /// first time something reads [sanMoves]: the desktop explorer only shows
  /// the bar, so it never pays for the conversion.
  ExplorerPvLine.fromUci({
    this.evaluation,
    this.mate,
    required String baseFen,
    required this.uciMoves,
  }) : _sanMoves = null,
       _sanBaseFen = baseFen;

  final double? evaluation;
  final int? mate;
  final List<String> uciMoves;
  final String? _sanBaseFen;
  List<String>? _sanMoves;

  List<String> get sanMoves =>
      _sanMoves ??= explorerUciToSanMoves(_sanBaseFen ?? '', uciMoves);

  bool get isEmpty => sanMoves.isEmpty;

  String get displayEval {
    if (mate != null && mate != 0) return '#$mate';
    if (evaluation != null) {
      final sign = evaluation! > 0 ? '+' : '';
      return '$sign${evaluation!.toStringAsFixed(1)}';
    }
    return '';
  }
}

/// SAN for [uciMoves] played from [baseFen], stopping at the first move that
/// is not legal there.
@visibleForTesting
List<String> explorerUciToSanMoves(String baseFen, List<String> uciMoves) {
  if (uciMoves.isEmpty) return const [];
  final sanMoves = <String>[];
  var currentFen = baseFen;

  for (final uci in uciMoves) {
    if (uci.length < 4) break;
    try {
      final position = Chess.fromSetup(Setup.parseFen(currentFen));
      final from = Square.fromName(uci.substring(0, 2));
      final to = Square.fromName(uci.substring(2, 4));
      Role? promotion;
      if (uci.length > 4) promotion = Role.fromChar(uci[4]);

      final move = NormalMove(from: from, to: to, promotion: promotion);
      final result = position.makeSan(move);
      sanMoves.add(result.$2);
      currentFen = result.$1.fen;
    } catch (_) {
      break;
    }
  }
  return sanMoves;
}

class ExplorerEvalState {
  final double? evaluation;
  final int? mate;
  final int depth;
  final bool isEvaluating;
  final String fen;
  final List<ExplorerPvLine> pvLines;

  const ExplorerEvalState({
    this.evaluation,
    this.mate,
    this.depth = 0,
    this.isEvaluating = false,
    this.fen = '',
    this.pvLines = const [],
  });

  ExplorerEvalState copyWith({
    double? evaluation,
    int? mate,
    int? depth,
    bool? isEvaluating,
    String? fen,
    List<ExplorerPvLine>? pvLines,
    bool clearEval = false,
    bool clearMate = false,
  }) {
    return ExplorerEvalState(
      evaluation: clearEval ? null : (evaluation ?? this.evaluation),
      mate: clearMate ? null : (mate ?? this.mate),
      depth: depth ?? this.depth,
      isEvaluating: isEvaluating ?? this.isEvaluating,
      fen: fen ?? this.fen,
      pvLines: pvLines ?? this.pvLines,
    );
  }
}

class ExplorerEvalNotifier extends StateNotifier<ExplorerEvalState> {
  ExplorerEvalNotifier(this.ref) : super(const ExplorerEvalState());

  final String _ownerId = StockfishSingleton.generateOwnerId(
    'explorer_eval',
    0,
  );
  final Ref ref;

  /// Simple monotonic generation counter. Incremented every time a new
  /// evaluation starts or the engine is disabled/disposed. Callbacks check
  /// their captured generation against the current one — if they differ,
  /// the callback is stale and is silently dropped.
  int _generation = 0;

  bool _isDisposed = false;
  bool _engineEnabled = true;

  /// Watchdog timer that detects stalled evaluations and forces a retry.
  Timer? _evalWatchdog;
  int _consecutiveWatchdogTimeouts = 0;
  static const Duration _watchdogInterval = Duration(seconds: 5);
  static const int _maxWatchdogRetries = 3;

  /// Engine output is applied at most this often, as the board's eval does:
  /// Stockfish prints many lines a second and each one used to be a new
  /// state, a rebuild and two depth-tracker writes.
  static const Duration _minUiUpdateInterval = Duration(milliseconds: 80);
  Timer? _uiUpdateTimer;
  DateTime? _lastUiUpdateAt;
  int? _pendingGeneration;
  String _pendingFen = '';
  List<Pv>? _pendingPvs;
  int _pendingDepth = 0;
  int _pendingKnodes = 0;

  // ---------------------------------------------------------------
  // Position key — ignores halfmove/fullmove counters
  // ---------------------------------------------------------------

  String _positionKey(String fen) {
    final parts = fen.trim().split(_whitespace);
    if (parts.length < 4) return fen.trim();
    return parts.take(4).join(' ');
  }

  // ---------------------------------------------------------------
  // Public API
  // ---------------------------------------------------------------

  void setEngineEnabled({
    required bool enabled,
    required String fen,
    bool force = false,
  }) {
    _engineEnabled = enabled;

    if (!enabled) {
      _generation++;
      _stopAndClear(reason: 'disabled');
      return;
    }

    if (fen.trim().isEmpty) return;
    evaluatePosition(fen, force: force);
  }

  Future<void> evaluatePosition(String fen, {bool force = false}) async {
    final normalizedFen = fen.trim();
    if (_isDisposed ||
        !_engineEnabled ||
        normalizedFen.isEmpty ||
        normalizedFen.split(' ').length < 4) {
      return;
    }

    final normalizedKey = _positionKey(normalizedFen);
    final stateKey = _positionKey(state.fen);
    final isSamePosition = stateKey == normalizedKey;

    // Skip if we already have results or are evaluating this position.
    if (!force && isSamePosition) {
      if (state.isEvaluating || state.pvLines.isNotEmpty) return;
    }

    // Skip if forced but we already have meaningful results for this FEN.
    if (force && isSamePosition && state.pvLines.isNotEmpty) return;

    // Bump generation so any in-flight callbacks from the previous
    // evaluation see a stale generation and are silently dropped.
    // Do NOT fire-and-forget cancelEvaluationsForOwner here — it races
    // with the new enqueue and can cancel the freshly added job.
    // StockfishSingleton already handles preemption for same-owner
    // isCurrentPosition jobs internally.
    final gen = ++_generation;
    _cancelPendingSearchUpdate();
    _lastUiUpdateAt = null;

    if (!isSamePosition) {
      final tracker = ref.read(engineDepthTrackerProvider.notifier);
      tracker.clear(
        EngineComponent.evaluationGauge,
        reason: 'opening explorer new position',
      );
      tracker.clear(
        EngineComponent.principalVariation,
        reason: 'opening explorer new position',
      );
    }

    state = state.copyWith(
      fen: normalizedFen,
      isEvaluating: true,
      depth: isSamePosition ? state.depth : 0,
      clearEval: !isSamePosition,
      clearMate: !isSamePosition,
      pvLines: isSamePosition ? state.pvLines : const [],
    );

    final settings =
        ref.read(engineSettingsProviderNew).valueOrNull ??
        const EngineSettings();
    final multiPv = settings.multiPvForStockfish().clamp(1, 5);
    final maxDepth = settings.maxDepthFor(EngineComponent.evaluationGauge);
    final searchDuration = settings.searchDurationFor(
      EngineComponent.evaluationGauge,
    );

    debugPrint(
      '🔍 EXPLORER EVAL: Starting for ${normalizedKey.split(' ').first} '
      '(gen=$gen, owner=$_ownerId)',
    );

    // ---------------------------------------------------------------
    // 1️⃣  Check Gamebase first (New!)
    // ---------------------------------------------------------------
    try {
      final gamebase = ref.read(gamebaseRepositoryProvider);
      final gamebaseEval = await gamebase
          .getEvalByFen(normalizedFen)
          .timeout(const Duration(milliseconds: 800), onTimeout: () => null);

      if (gamebaseEval != null && _isStale(gen) == false) {
        final lines = _parsePvLines(gamebaseEval.pvs, normalizedFen);
        if (lines.isNotEmpty) {
          final first = lines.first;
          final fenParts = normalizedFen.split(' ');
          final sideToMove = fenParts.length >= 2 ? fenParts[1] : 'w';
          final cp =
              gamebaseEval.pvs.isNotEmpty ? gamebaseEval.pvs.first.cp : 0;
          debugPrint(
            '💎 EVAL SOURCE (explorer): GAMEBASE - fen=$normalizedFen, side=$sideToMove, cp=$cp, depth=${gamebaseEval.depth}',
          );

          final persist = ref.read(persistCloudEvalProvider);
          if (gamebaseEval.depth >= 20) {
            unawaited(
              Future.wait<void>([
                persist.call(normalizedFen, gamebaseEval),
                ref
                    .read(localEvalCacheProvider)
                    .save(
                      normalizedFen,
                      gamebaseEval,
                      multiPV:
                          gamebaseEval.requestedMultiPv ??
                          gamebaseEval.pvs.length,
                    ),
              ]).catchError((_) => <void>[]),
            );
          } else {
            unawaited(
              ref
                  .read(localEvalCacheProvider)
                  .save(
                    normalizedFen,
                    gamebaseEval,
                    multiPV:
                        gamebaseEval.requestedMultiPv ??
                        gamebaseEval.pvs.length,
                  )
                  .catchError((_) => null),
            );
          }

          state = state.copyWith(
            evaluation: first.evaluation,
            mate: first.mate,
            depth: gamebaseEval.depth,
            pvLines: lines,
            isEvaluating: false,
            clearMate: first.mate == null,
          );
          _updateDepthTracking(
            depth: gamebaseEval.depth,
            knodes: gamebaseEval.knodes,
            fen: normalizedFen,
            allowDecrease: false,
            context: 'opening explorer gamebase',
          );
          return; // Skip Stockfish
        }
      }
      debugPrint(
        '⚪️ EVAL SOURCE (explorer): GAMEBASE MISS - fen=$normalizedFen',
      );
    } catch (e) {
      debugPrint('⚠️ EXPLORER EVAL: Gamebase error: $e');
    }

    // ---------------------------------------------------------------
    // 2️⃣  Fallback to Stockfish
    // ---------------------------------------------------------------
    debugPrint(
      '🟢 EVAL SOURCE (explorer): STOCKFISH FALLBACK - fen=$normalizedFen',
    );
    _scheduleWatchdog(gen, normalizedFen);

    StockfishSingleton()
        .evaluatePosition(
          normalizedFen,
          depth: maxDepth,
          searchDuration: searchDuration,
          maxDepth: maxDepth,
          multiPV: multiPv,
          isCurrentPosition: true,
          allowCache: false,
          ownerId: _ownerId,
          // Whole bursts only (ranks 1..N of one depth), as the board's eval
          // reads them: a rank is never paired with another depth's lines.
          completePvBatches: true,
          onDepthUpdate: (depth, knodes) {
            if (_isStale(gen)) return;
            _scheduleSearchUpdate(
              generation: gen,
              fen: normalizedFen,
              depth: depth,
              knodes: knodes,
            );
          },
          onPvUpdate: (pvs, depth) {
            if (_isStale(gen)) return;
            if (!pvs.any((pv) => pv.moves.trim().isNotEmpty)) return;

            // Got real data — cancel watchdog and reset timeout counter.
            _cancelWatchdog();
            _consecutiveWatchdogTimeouts = 0;

            _scheduleSearchUpdate(
              generation: gen,
              fen: normalizedFen,
              pvs: pvs,
              depth: depth,
              knodes: 0,
            );
          },
        )
        .then((result) {
          _cancelWatchdog();
          if (_isStale(gen)) return;
          _flushPendingSearchUpdate();

          if (result.isCancelled) {
            debugPrint(
              '🛑 EXPLORER EVAL: Cancelled for ${normalizedKey.split(' ').first} (gen=$gen)',
            );
            if (!_isStale(gen)) {
              // Job was preempted (likely by another provider). Cancel our
              // own Stockfish jobs first, then retry after a brief delay.
              // Cancelling first prevents the retry from coalescing with a
              // still-running job whose callbacks reference a stale generation
              // (which causes watchdog loops and perpetual "..." states).
              debugPrint(
                '🔄 EXPLORER EVAL: Scheduling retry after cancellation',
              );
              state = state.copyWith(isEvaluating: false);
              StockfishSingleton().cancelEvaluationsForOwner(_ownerId).then((
                _,
              ) {
                Future.delayed(const Duration(milliseconds: 300), () {
                  if (!_isDisposed &&
                      mounted &&
                      _engineEnabled &&
                      _positionKey(state.fen) == normalizedKey) {
                    evaluatePosition(normalizedFen, force: true);
                  }
                });
              });
            }
            return;
          }

          final lines = _parsePvLines(
            result.pvs.where((pv) => pv.moves.trim().isNotEmpty).toList(),
            normalizedFen,
          );

          if (lines.isNotEmpty) {
            final first = lines.first;
            final finalDepth = result.depth > 0 ? result.depth : state.depth;
            final resolvedDepth =
                finalDepth > state.depth ? finalDepth : state.depth;

            state = state.copyWith(
              evaluation: first.evaluation,
              mate: first.mate,
              depth: resolvedDepth,
              isEvaluating: false,
              pvLines: lines,
              clearMate: first.mate == null,
            );
            _updateDepthTracking(
              depth: resolvedDepth,
              knodes: result.knodes,
              fen: normalizedFen,
              allowDecrease: false,
              context: 'opening explorer final',
            );
            debugPrint(
              '✅ EXPLORER EVAL: Complete depth=$resolvedDepth '
              'pvs=${lines.length} (gen=$gen)',
            );
          } else {
            final hasStableData = state.pvLines.isNotEmpty;
            state = state.copyWith(
              depth: state.depth,
              isEvaluating: false,
              pvLines: hasStableData ? state.pvLines : const [],
              clearEval: !hasStableData,
              clearMate: !hasStableData,
            );
            debugPrint('⚠️ EXPLORER EVAL: No lines returned (gen=$gen)');
          }
        })
        .catchError((Object e, StackTrace __) {
          if (_isStale(gen)) return;
          _flushPendingSearchUpdate();
          debugPrint('❌ EXPLORER EVAL: Error $e (gen=$gen)');
          state = state.copyWith(isEvaluating: false);
        });
  }

  // ---------------------------------------------------------------
  // Internals
  // ---------------------------------------------------------------

  bool _isStale(int gen) => _isDisposed || !mounted || gen != _generation;

  void _scheduleSearchUpdate({
    required int generation,
    required String fen,
    List<Pv>? pvs,
    required int depth,
    required int knodes,
  }) {
    if (_pendingGeneration != generation) {
      _cancelPendingSearchUpdate();
      _pendingGeneration = generation;
    }
    _pendingFen = fen;
    if (pvs != null) _pendingPvs = pvs;
    if (depth > _pendingDepth) _pendingDepth = depth;
    if (knodes > 0) _pendingKnodes = knodes;

    final now = DateTime.now();
    final last = _lastUiUpdateAt;
    if (last == null || now.difference(last) >= _minUiUpdateInterval) {
      _flushPendingSearchUpdate(now: now);
      return;
    }
    _uiUpdateTimer ??= Timer(_minUiUpdateInterval - now.difference(last), () {
      _uiUpdateTimer = null;
      _flushPendingSearchUpdate();
    });
  }

  /// Applies the latest depth and lines gathered since the last update, the
  /// same way each engine line used to be applied on its own.
  void _flushPendingSearchUpdate({DateTime? now}) {
    final generation = _pendingGeneration;
    if (generation == null) return;
    final fen = _pendingFen;
    final pvs = _pendingPvs;
    final pendingDepth = _pendingDepth;
    final knodes = _pendingKnodes;
    _cancelPendingSearchUpdate();
    if (_isStale(generation)) return;
    _lastUiUpdateAt = now ?? DateTime.now();

    final depth = pendingDepth > state.depth ? pendingDepth : state.depth;
    final lines =
        pvs == null ? const <ExplorerPvLine>[] : _parsePvLines(pvs, fen);
    if (lines.isNotEmpty) {
      final first = lines.first;
      state = state.copyWith(
        evaluation: first.evaluation,
        mate: first.mate,
        depth: depth,
        pvLines: lines,
        isEvaluating: true,
        clearMate: first.mate == null,
      );
    } else if (depth != state.depth || !state.isEvaluating) {
      state = state.copyWith(depth: depth, isEvaluating: true);
    }
    _updateDepthTracking(
      depth: depth,
      knodes: knodes,
      fen: fen,
      allowDecrease: false,
      context: pvs == null ? 'opening explorer depth' : 'opening explorer pv',
    );
  }

  void _cancelPendingSearchUpdate() {
    _uiUpdateTimer?.cancel();
    _uiUpdateTimer = null;
    _pendingGeneration = null;
    _pendingFen = '';
    _pendingPvs = null;
    _pendingDepth = 0;
    _pendingKnodes = 0;
  }

  void _scheduleWatchdog(int gen, String fen) {
    _cancelWatchdog();
    _evalWatchdog = Timer(_watchdogInterval, () {
      if (_isStale(gen) || !state.isEvaluating) return;

      // Evaluation is still running with no PV data — likely stuck.
      _consecutiveWatchdogTimeouts++;
      debugPrint(
        '⚠️ EXPLORER EVAL WATCHDOG: Stalled for $fen '
        '(consecutive: $_consecutiveWatchdogTimeouts)',
      );

      if (_consecutiveWatchdogTimeouts >= _maxWatchdogRetries) {
        debugPrint('🔧 EXPLORER EVAL WATCHDOG: Forcing Stockfish recovery');
        _consecutiveWatchdogTimeouts = 0;
        // Bump generation BEFORE cancelling so the cancelled job's .then
        // callback sees a stale generation and does NOT schedule its own
        // retry. Only forceRecovery().then will retry — preventing double
        // evaluatePosition calls that coalesce and break streaming callbacks.
        _flushPendingSearchUpdate();
        _generation++;
        state = state.copyWith(isEvaluating: false);
        StockfishSingleton().cancelEvaluationsForOwner(_ownerId);
        StockfishSingleton().forceRecovery().then((_) {
          if (!_isDisposed && mounted && _engineEnabled) {
            evaluatePosition(fen, force: true);
          }
        });
        return;
      }

      // Cancel stuck job. Do NOT schedule a retry here — the cancelled
      // job's `.then` callback already handles retry after cancellation.
      // Retrying from BOTH the watchdog AND `.then` causes double
      // evaluatePosition calls that coalesce and invalidate callbacks.
      _flushPendingSearchUpdate();
      state = state.copyWith(isEvaluating: false);
      StockfishSingleton().cancelEvaluationsForOwner(_ownerId);
    });
  }

  void _cancelWatchdog() {
    _evalWatchdog?.cancel();
    _evalWatchdog = null;
  }

  List<ExplorerPvLine> _parsePvLines(List<Pv> pvs, String fen) {
    final lines = <ExplorerPvLine>[];
    for (final pv in pvs) {
      if (pv.moves.trim().isEmpty) continue;
      final normalizedEval = _pvToWhiteEval(pv, fen);
      final normalizedMate = _pvToWhiteMate(pv, fen);
      lines.add(
        ExplorerPvLine.fromUci(
          evaluation: normalizedEval,
          mate:
              (normalizedMate != null && normalizedMate != 0)
                  ? normalizedMate
                  : null,
          baseFen: fen,
          uciMoves: pv.moves.trim().split(_whitespace),
        ),
      );
    }
    return lines;
  }

  void _updateDepthTracking({
    required int depth,
    required int knodes,
    required String fen,
    required bool allowDecrease,
    required String context,
  }) {
    final progress = EngineSearchProgress(
      depth: depth,
      kiloNodes: knodes,
      fenFragment: fen,
    );
    final tracker = ref.read(engineDepthTrackerProvider.notifier);
    tracker.update(
      component: EngineComponent.evaluationGauge,
      progress: progress,
      context: context,
      allowDecrease: allowDecrease,
    );
    tracker.update(
      component: EngineComponent.principalVariation,
      progress: progress,
      context: context,
      allowDecrease: allowDecrease,
    );
  }

  void _stopAndClear({required String reason}) {
    _cancelPendingSearchUpdate();
    StockfishSingleton().cancelEvaluationsForOwner(_ownerId);
    if (_isDisposed) {
      // Container is in the middle of teardown — touching `ref.read` or
      // assigning to `state` would throw. The tracker and StateNotifier
      // state are about to be GC'd anyway.
      return;
    }
    final tracker = ref.read(engineDepthTrackerProvider.notifier);
    tracker.clear(
      EngineComponent.evaluationGauge,
      reason: 'opening explorer $reason',
    );
    tracker.clear(
      EngineComponent.principalVariation,
      reason: 'opening explorer $reason',
    );
    state = state.copyWith(
      isEvaluating: false,
      depth: 0,
      pvLines: const [],
      clearEval: true,
      clearMate: true,
    );
  }

  int _whitePerspectiveCp(Pv pv, String fen) {
    if (pv.whitePerspective) return pv.cp;
    final isWhiteToMove =
        fen.split(' ').length > 1 ? fen.split(' ')[1] == 'w' : true;
    return isWhiteToMove ? pv.cp : -pv.cp;
  }

  int? _whitePerspectiveMate(Pv pv, String fen) {
    final mate = pv.mate;
    if (mate == null || mate == 0) return mate;
    if (pv.whitePerspective) return mate;
    final isWhiteToMove =
        fen.split(' ').length > 1 ? fen.split(' ')[1] == 'w' : true;
    return isWhiteToMove ? mate : -mate;
  }

  double _pvToWhiteEval(Pv pv, String fen) {
    final cp = _whitePerspectiveCp(pv, fen);
    if (cp.abs() >= 100000) {
      return cp.isNegative ? -10.0 : 10.0;
    }
    return cp / 100.0;
  }

  int? _pvToWhiteMate(Pv pv, String fen) {
    final mate = _whitePerspectiveMate(pv, fen);
    if (mate == null || mate == 0) return null;
    return mate;
  }

  @override
  void dispose() {
    _isDisposed = true;
    _engineEnabled = false;
    _generation++;
    _cancelWatchdog();
    _stopAndClear(reason: 'dispose');
    super.dispose();
  }
}

final explorerEvalProvider =
    StateNotifierProvider.autoDispose<ExplorerEvalNotifier, ExplorerEvalState>(
      (ref) => ExplorerEvalNotifier(ref),
    );
