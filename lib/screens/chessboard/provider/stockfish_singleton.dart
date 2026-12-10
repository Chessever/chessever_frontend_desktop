import 'dart:async';
import 'package:chessever/desktop/services/engine/complete_pv_batch.dart';
import 'package:chessever/desktop/services/engine/legal_root_moves.dart';
import 'package:chessever/repository/lichess/cloud_eval/cloud_eval.dart';
import 'package:chessever/screens/chessboard/provider/stockfish_native_stdin.dart'
    if (dart.library.js_interop) 'package:chessever/screens/chessboard/provider/stockfish_native_stdin_web.dart';
import 'package:flutter/foundation.dart';
// On macOS / Windows the upstream `package:stockfish` ships no native libs, so
// we route through a façade that spawns a Stockfish binary as a subprocess
// and re-exposes the same `Stockfish` / `StockfishState` API.
import 'package:chessever/desktop/services/engine/stockfish_facade.dart';
import 'package:chessever/providers/engine_settings_provider.dart';
import 'package:chessever/utils/host_platform.dart';

/// Per-job queue and search lines (cache hits, coalescing, queue moves, each
/// search's start and result). Release builds skip them: each was a string
/// built for every card and board search, and on the web Sentry kept every
/// one as a breadcrumb. Failures, stalls and engine lifecycle still log.
const bool _logStockfishJobs = kDebugMode;

// Parsed out of every `info` line, often dozens a second with MultiPV.
// Built once: on dart2wasm each RegExp construction is a JS round trip.
final _infoDepthPattern = RegExp(r'depth (\d+)');
final _infoNodesPattern = RegExp(r'nodes (\d+)');
final _infoPvPattern = RegExp(r'\bpv (.+)');
final _infoMultiPvPattern = RegExp(r'multipv (\d+)');
final _infoScoreCpPattern = RegExp(r'score cp (-?\d+)');
final _infoScoreMatePattern = RegExp(r'score mate (-?\d+)');

@visibleForTesting
List<Pv> normalizeStockfishPvsToWhitePerspective(List<Pv> pvs, String fen) {
  if (pvs.isEmpty) return pvs;

  final fenParts = fen.split(' ');
  final isWhiteToMove = fenParts.length > 1 ? fenParts[1] == 'w' : true;

  return pvs
      .map(
        (pv) => Pv(
          moves: pv.moves,
          cp: isWhiteToMove ? pv.cp : -pv.cp,
          isMate: pv.isMate,
          mate: pv.mate == null ? null : (isWhiteToMove ? pv.mate : -pv.mate!),
          whitePerspective: true,
        ),
      )
      .toList(growable: false);
}

// Enhanced CloudEval class with cancellation support
class EnhancedCloudEval {
  final String fen;
  final int knodes;
  final int depth;
  final List<Pv> pvs;
  final bool isCancelled;
  final bool fromWhitePerspective; // Track perspective for correct evaluation
  final int? requestedMultiPv;

  const EnhancedCloudEval({
    required this.fen,
    required this.knodes,
    required this.depth,
    required this.pvs,
    this.isCancelled = false,
    this.fromWhitePerspective = true,
    this.requestedMultiPv,
  });
}

class StockfishUnavailableException implements Exception {
  StockfishUnavailableException(this.message);

  final String message;

  @override
  String toString() => message;
}

class _StockfishInitializationSuperseded implements Exception {
  const _StockfishInitializationSuperseded();
}

@visibleForTesting
bool shouldUseStockfishEvaluationCache({
  required bool allowCache,
  required bool isCurrentPosition,
}) {
  return allowCache && !isCurrentPosition;
}

@visibleForTesting
Duration stockfishReadyTimeout({
  required Duration requested,
  required bool isAndroid,
  required bool isDesktop,
}) {
  if (isAndroid) {
    return Duration(milliseconds: requested.inMilliseconds + 1000);
  }
  if (isDesktop && requested < desktopStockfishColdStartTimeout) {
    return desktopStockfishColdStartTimeout;
  }
  return requested;
}

/// Creates the shared initialization signal with an error observer attached.
///
/// The owner still throws failures to its caller and concurrent callers can
/// still await this future. The observer only prevents a sole caller's mirrored
/// coordination error from becoming an unhandled asynchronous exception.
@visibleForTesting
Completer<void> guardedStockfishInitializationCompleter() {
  final completer = Completer<void>();
  completer.future.ignore();
  return completer;
}

/// Production UCI search command. Defaults preserve ordinary board searches;
/// bounded report jobs add a hard node ceiling alongside time and depth.
String stockfishReportGoCommand({
  required int depth,
  Duration? searchDuration,
  int? maxDepth,
  int? maxNodes,
}) {
  final base =
      searchDuration == null
          ? 'go depth $depth'
          : 'go movetime ${searchDuration.inMilliseconds}${maxDepth == null ? '' : ' depth $maxDepth'}';
  return '$base${maxNodes == null ? '' : ' nodes $maxNodes'}';
}

class StockfishSingleton {
  StockfishSingleton._();

  /// Isolated UCI transport seam; never replaces the application's singleton.
  @visibleForTesting
  StockfishSingleton.withEngineForTesting(Stockfish engine) : _engine = engine;
  static final StockfishSingleton _i = StockfishSingleton._();
  factory StockfishSingleton() => _i;

  /// Monotonically increasing counter used to generate unique owner IDs.
  /// Prevents race conditions when the same game is opened rapidly —
  /// each provider instance gets a distinct ownerId even for the same game.
  static int _ownerGeneration = 0;

  /// Returns a unique owner ID incorporating the game identity and a generation
  /// counter. Call once per provider creation.
  static String generateOwnerId(String gameId, int index) {
    return '${gameId}_${index}_${_ownerGeneration++}';
  }

  Stockfish? _engine;
  _EvalJob? _currentJob;
  StreamSubscription? _currentSubscription;
  final Map<String, EnhancedCloudEval> _evaluationCache = {};
  final List<_EvalJob> _jobQueue = []; // Queue for pending evaluations
  final Map<String, _EvalJob> _pendingJobs = {}; // Keyed by cacheKey
  bool _isProcessing = false; // Flag to prevent concurrent processing
  int _queueGeneration = 0; // Incremented on cancelAll to signal stale loops
  bool _isInitializing =
      false; // Lock to prevent concurrent engine initialization
  int _engineLifecycleGeneration = 0;
  Completer<void>? _engineRecoveryCompleter;
  bool _previousJobCompleted =
      true; // Track if last job ended via bestmove (engine idle)
  Completer<void>? _initCompleter; // Completer for waiting on initialization
  static const int _maxQueueSize = 60; // Soft cap to avoid backlog
  static const int _maxBackgroundBacklog =
      24; // Cap low-priority backlog to protect visible-board responsiveness
  bool _localEngineUnavailable = false;

  // Global instance lock to prevent "Multiple instances not supported" on Android
  // Android's native Stockfish library requires strict single-instance management
  Completer<void>? _instanceLock;
  DateTime? _lastDisposeTime; // Track when engine was last disposed
  static const Duration _androidMinDisposalWait = Duration(milliseconds: 800);
  static const Duration _iosMinDisposalWait = Duration(milliseconds: 100);

  @visibleForTesting
  Future<void> ensureEngineReadyForTesting() => _ensureEngineReady();

  @visibleForTesting
  Future<void Function()> acquireInstanceLockForTesting() =>
      _acquireInstanceLock();

  @visibleForTesting
  bool get instanceLockHeldForTesting =>
      _instanceLock != null && !_instanceLock!.isCompleted;

  @visibleForTesting
  int get engineLifecycleGenerationForTesting => _engineLifecycleGeneration;

  /// Get the minimum disposal wait time based on platform
  Duration get _minDisposalWait {
    try {
      return hostIsAndroid ? _androidMinDisposalWait : _iosMinDisposalWait;
    } catch (_) {
      // Fallback for web or test environments
      return _iosMinDisposalWait;
    }
  }

  /// Check if we're on Android (needs stricter instance management)
  bool get _isAndroid {
    try {
      return hostIsAndroid;
    } catch (_) {
      return false;
    }
  }

  /// Desktop drives a separate engine process; readiness is gated on process
  /// spawn + UCI handshake rather than an in-process FFI init.
  bool get _isDesktop {
    try {
      return hostIsMacOS || hostIsWindows || hostIsLinux;
    } catch (_) {
      return false;
    }
  }

  Future<EnhancedCloudEval> evaluatePosition(
    String fen, {
    int depth = 15,
    Duration? searchDuration,
    int? maxDepth,
    int? maxNodes,
    int multiPV = 3,
    Function(int depth, int knodes)? onDepthUpdate,
    Function(List<Pv> pvs, int depth)? onPvUpdate,
    bool isCurrentPosition =
        false, // Priority flag for user's currently viewed position
    bool allowCache = true,
    String? ownerId, // Owner ID for per-provider job isolation
    bool completePvBatches = false,
    bool infiniteSearch = false,
    bool Function()? isRequestCurrent,
  }) async {
    if (_isLocalEngineUnavailable || isRequestCurrent?.call() == false) {
      return _cancelledEval(fen, requestedMultiPv: multiPV);
    }

    // Validate depth range (only if using depth-based search)
    if (searchDuration == null && (depth < 1 || depth > 99)) {
      throw ArgumentError('Depth must be between 1 and 99, got: $depth');
    }

    // Validate FEN string
    if (fen.isEmpty || fen.split(' ').length < 4) {
      throw ArgumentError('Invalid FEN string: $fen');
    }

    // A complete batch can only contain real legal root choices. The
    // dartchess source-square map includes immobile pieces and is not a count.
    if (completePvBatches) {
      final available = legalStockfishRootMoveCount(fen);
      if (available > 0 && available < multiPV) multiPV = available;
    }

    // Create cache key including side to move for perspective-aware caching
    // Cache key is FEN-based only - same position = same eval regardless of requester
    final fenParts = fen.split(' ');
    final sideToMove = fenParts.length > 1 ? fenParts[1] : 'w';
    final searchMode =
        infiniteSearch
            ? 'infinite'
            : searchDuration != null
            ? 'time_${searchDuration.inMilliseconds}'
            : 'depth_$depth';
    final boundsKey =
        maxNodes == null ? '' : '_nodes${maxNodes}_maxDepth$maxDepth';
    final cacheKey = '${fen}_${searchMode}_pv${multiPV}_$sideToMove$boundsKey';

    // Job key includes ownerId to isolate jobs per provider
    // This prevents different providers from sharing completers (which caused wrong evals)
    final jobKey = ownerId != null ? '${cacheKey}_$ownerId' : cacheKey;

    final useEvaluationCache = shouldUseStockfishEvaluationCache(
      allowCache: allowCache,
      isCurrentPosition: isCurrentPosition,
    );

    if (useEvaluationCache && _evaluationCache.containsKey(cacheKey)) {
      if (_logStockfishJobs) {
        debugPrint('📦 CACHE HIT for $fen');
      }
      return _evaluationCache[cacheKey]!;
    }

    // Deduplicate: only coalesce with jobs from the SAME owner
    // Different owners get separate jobs to ensure results go to the correct provider
    if (_currentJob?.key == jobKey) {
      if (_logStockfishJobs) {
        debugPrint(
          '📋 QUEUE: Coalesced with CURRENT job for $fen (owner: $ownerId)',
        );
      }
      return _currentJob!.completer.future;
    }
    final pending = _pendingJobs[jobKey];
    if (pending != null) {
      if (pending.fen == fen &&
          isCurrentPosition &&
          pending.searchDuration != searchDuration) {
        _pendingJobs.remove(jobKey);
        _jobQueue.remove(pending);
        if (!pending.completer.isCompleted) {
          pending.completer.complete(
            EnhancedCloudEval(
              fen: pending.fen,
              knodes: 0,
              depth: 0,
              pvs: [Pv(moves: '', cp: 0, mate: 0)],
              isCancelled: true,
              requestedMultiPv: pending.multiPV,
            ),
          );
        }
        if (_logStockfishJobs) {
          debugPrint('🔄 QUEUE: Replaced pending job (duration changed)');
        }
      } else {
        if (_logStockfishJobs) {
          debugPrint(
            '📋 QUEUE: Coalesced with PENDING job for $fen (owner: $ownerId)',
          );
        }
        return pending.completer.future;
      }
    }

    // If this is the active board position, cancel any in-progress job for a
    // different FEN when it is safe to preempt:
    // - always preempt low-priority jobs (isCurrentPosition == false)
    // - preempt same-owner current jobs
    // - when ownerId is known, preempt ANY current job (including cross-owner)
    //   because only one position can be "current" at a time — the user is
    //   looking at one screen, so the previous current-position job is obsolete.
    //   Cross-owner cancellation loops are prevented by the fact that cancelled
    //   providers do NOT auto-retry (explorer drops stale callbacks, chess board
    //   checks visibility before re-evaluating).
    final canPreemptCurrent =
        _currentJob != null &&
        _currentJob!.fen != fen &&
        !_currentJob!.completer.isCompleted &&
        (!_currentJob!.isCurrentPosition ||
            (ownerId == null ? _currentJob!.ownerId == null : true));
    if (isCurrentPosition && canPreemptCurrent) {
      if (_logStockfishJobs) {
        debugPrint(
          '🛑 QUEUE: Cancelling in-flight evaluation for ${_currentJob!.fen} → new position $fen',
        );
      }
      await _cancelCurrentEvaluation();
    }

    // Cancellation can yield while a newer board request takes ownership.
    if (isRequestCurrent?.call() == false) {
      return _cancelledEval(fen, requestedMultiPv: multiPV);
    }

    // When a high-priority (isCurrentPosition) job arrives, aggressively
    // clean the queue:
    // 1. Drop same-owner duplicate current-position jobs for other FENs
    // 2. Drop ALL low-priority background jobs (game cards, etc.) — the user
    //    navigated to a new screen, so stale background evals are wasted work
    //    that would delay the visible analysis by minutes.
    if (isCurrentPosition && _jobQueue.isNotEmpty) {
      int droppedCount = 0;
      _jobQueue.removeWhere((job) {
        final sameOwner =
            ownerId == null
                ? job.ownerId == null
                : (job.ownerId == ownerId || job.ownerId == null);
        final isDuplicateHighPriority =
            job.isCurrentPosition && sameOwner && job.fen != fen;
        final isLowPriority = !job.isCurrentPosition;

        if (isDuplicateHighPriority || isLowPriority) {
          _pendingJobs.remove(job.key);
          if (!job.completer.isCompleted) {
            job.completer.complete(
              EnhancedCloudEval(
                fen: job.fen,
                knodes: 0,
                depth: 0,
                pvs: [Pv(moves: '', cp: 0, mate: 0)],
                isCancelled: true,
                requestedMultiPv: job.multiPV,
              ),
            );
          }
          droppedCount++;
          return true;
        }
        return false;
      });
      if (droppedCount > 0) {
        if (_logStockfishJobs) {
          debugPrint(
            '🗑️ QUEUE: Dropped $droppedCount pending jobs (priority cleanup)',
          );
        }
      }
    }

    // Back-pressure for low-priority workloads (game cards/background lookups).
    // Android is slower at draining native evaluations, so prevent unbounded
    // fallback requests from starving on-screen board analysis.
    final backlogSize = _jobQueue.length + (_currentJob != null ? 1 : 0);
    if (!isCurrentPosition && backlogSize >= _maxBackgroundBacklog) {
      if (_logStockfishJobs) {
        debugPrint(
          '🛑 QUEUE: Skipping low-priority eval for $fen (backlog: $backlogSize)',
        );
      }
      return EnhancedCloudEval(
        fen: fen,
        knodes: 0,
        depth: 0,
        pvs: [Pv(moves: '', cp: 0, mate: 0)],
        isCancelled: true,
        requestedMultiPv: multiPV,
      );
    }

    // Create job and add to queue
    final completer = Completer<EnhancedCloudEval>();
    final job = _EvalJob(
      fen,
      depth,
      jobKey,
      cacheKey,
      completer,
      searchDuration: searchDuration,
      maxDepth: maxDepth,
      maxNodes: maxNodes,
      multiPV: multiPV,
      onDepthUpdate: onDepthUpdate,
      onPvUpdate: onPvUpdate,
      isCurrentPosition: isCurrentPosition,
      allowCache: allowCache,
      ownerId: ownerId,
      completePvBatches: completePvBatches,
      infiniteSearch: infiniteSearch,
      isRequestCurrent: isRequestCurrent,
    );

    // PRIORITY: Insert high-priority jobs at the front, low-priority at the back
    if (isCurrentPosition) {
      _jobQueue.insert(0, job); // Current position gets highest priority
      if (_logStockfishJobs) {
        debugPrint('🔥 PRIORITY: Current position job inserted at front');
      }
    } else {
      _jobQueue.add(job); // Background jobs go to the back
    }
    _pendingJobs[jobKey] = job;
    if (_logStockfishJobs) {
      debugPrint(
        '📋 QUEUE: Added job for $fen (queue size: ${_jobQueue.length}, priority: ${isCurrentPosition ? "HIGH" : "low"})',
      );
    }

    // Enforce soft cap: drop oldest overflow jobs safely
    while (_jobQueue.length > _maxQueueSize) {
      // Prefer dropping low-priority jobs first.
      // Front of queue contains highest-priority/current-position jobs.
      final int lowPriorityIndex = _jobQueue.lastIndexWhere(
        (job) => !job.isCurrentPosition,
      );
      final dropped =
          lowPriorityIndex >= 0
              ? _jobQueue.removeAt(lowPriorityIndex)
              : _jobQueue.removeLast();
      _pendingJobs.remove(dropped.key);
      if (!dropped.completer.isCompleted) {
        dropped.completer.complete(
          EnhancedCloudEval(
            fen: dropped.fen,
            knodes: 0,
            depth: 0,
            pvs: [Pv(moves: '', cp: 0, mate: 0)],
            isCancelled: true,
            requestedMultiPv: dropped.multiPV,
          ),
        );
      }
      if (_logStockfishJobs) {
        debugPrint(
          '🗑️ QUEUE: Dropped overflow job for ${dropped.fen} (priority: ${dropped.isCurrentPosition ? "HIGH" : "low"})',
        );
      }
    }

    // Start processing queue if not already processing
    if (!_isProcessing) {
      // _processQueue contains the recovery/error boundary for this detached
      // task. Marking it explicitly unawaited documents that no error is
      // allowed to escape into the root Flutter zone.
      unawaited(_processQueue());
    }

    final result = await completer.future;

    // Cache the result if it's valid (has actual moves, not just empty PVs)
    // CRITICAL: Don't cache timeout results with empty/partial PVs
    if (shouldUseStockfishEvaluationCache(
          allowCache: job.allowCache,
          isCurrentPosition: job.isCurrentPosition,
        ) &&
        !result.isCancelled &&
        result.pvs.isNotEmpty &&
        result.pvs.first.moves.isNotEmpty) {
      _evaluationCache[cacheKey] = result;
      if (_logStockfishJobs) {
        debugPrint(
          '✅ CACHED: Stockfish eval for $fen (depth=${result.depth}, cp=${result.pvs.first.cp})',
        );
      }
    } else if (result.pvs.isEmpty || result.pvs.first.moves.isEmpty) {
      if (_logStockfishJobs) {
        debugPrint(
          '⚠️ NOT CACHED: Stockfish returned empty/partial result for $fen',
        );
      }
    }

    return result;
  }

  bool get _isLocalEngineUnavailable {
    return _localEngineUnavailable || Stockfish.desktopEngineUnavailable;
  }

  EnhancedCloudEval _cancelledEval(
    String fen, {
    required int requestedMultiPv,
  }) {
    return EnhancedCloudEval(
      fen: fen,
      knodes: 0,
      depth: 0,
      pvs: [Pv(moves: '', cp: 0, mate: 0)],
      isCancelled: true,
      requestedMultiPv: requestedMultiPv,
    );
  }

  void _markLocalEngineUnavailable(Object error) {
    if (_localEngineUnavailable) return;
    _localEngineUnavailable = true;
    _completeQueuedJobsAsCancelled();
  }

  void _completeQueuedJobsAsCancelled() {
    for (final job in List<_EvalJob>.from(_jobQueue)) {
      _pendingJobs.remove(job.key);
      if (!job.completer.isCompleted) {
        job.completer.complete(
          _cancelledEval(job.fen, requestedMultiPv: job.multiPV),
        );
      }
    }
    _jobQueue.clear();
  }

  /// Pre-warms the Stockfish engine in the background so it's ready
  /// before the user first enables analysis. Call this on screen load.
  /// Safe to call multiple times — no-ops if already initializing or ready.
  Future<void> warmUp() async {
    if (_engine != null) return;
    if (_isInitializing) return;

    debugPrint('🔥 STOCKFISH: Pre-warming engine in background...');
    try {
      // Only initialize — do NOT call _processQueue or queue any job
      await _ensureEngineReady();
      // Leave engine idle at 'readyok', no 'go' command sent
      debugPrint('✅ STOCKFISH: Pre-warm complete, engine is ready and idle');
    } catch (e) {
      debugPrint('⚠️ STOCKFISH: Pre-warm failed (will retry on demand): $e');
    }
  }

  bool _searchHasStarted = false;
  Future<void>? _cancellationFuture;

  Future<void> _cancelCurrentEvaluation() {
    final pending = _cancellationFuture;
    if (pending != null) return pending;
    final operation = _cancelCurrentEvaluationNow();
    _cancellationFuture = operation;
    return operation.whenComplete(() {
      if (identical(_cancellationFuture, operation)) _cancellationFuture = null;
    });
  }

  Future<void> _cancelCurrentEvaluationNow() async {
    // Capture to a local so a concurrent caller racing through the await below
    // can't null _currentJob out from under us.
    final job = _currentJob;
    if (job == null || job.completer.isCompleted) return;
    _currentJob = null;

    final subscription = _currentSubscription;
    _currentSubscription = null;
    final engine = _engine;
    if (_searchHasStarted && engine != null) {
      _searchHasStarted = false;
      final stopped = Completer<void>();
      final drain = engine.stdout.listen((line) {
        if (line.trim().startsWith('bestmove') && !stopped.isCompleted) {
          stopped.complete();
        }
      });
      try {
        // readyok is permitted during go; only bestmove closes a search.
        engine.stdin = 'stop';
        await stopped.future.timeout(const Duration(milliseconds: 800));
        _previousJobCompleted = true;
      } catch (_) {
        if (identical(_engine, engine)) await _resetEngineAfterFailure();
      } finally {
        await drain.cancel();
      }
    }
    await subscription?.cancel();

    if (!job.completer.isCompleted) {
      job.completer.complete(
        EnhancedCloudEval(
          fen: job.fen,
          knodes: 0,
          depth: 0,
          pvs: [Pv(moves: '', cp: 0, mate: 0)],
          isCancelled: true,
          requestedMultiPv: job.multiPV,
        ),
      );
    }

    _pendingJobs.remove(job.key);

    // The queue may now reuse only a confirmed-idle or newly created engine.
  }

  Future<void> cancelAllEvaluations() async {
    // Cancel the jobs present at invocation, before yielding. A newer enable
    // request admitted while stop drains must not be erased by this old off.
    final queued = List<_EvalJob>.of(_jobQueue);
    _jobQueue.clear();
    for (final job in queued) {
      _pendingJobs.remove(job.key);
      if (!job.completer.isCompleted) {
        job.completer.complete(
          _cancelledEval(job.fen, requestedMultiPv: job.multiPV),
        );
      }
    }
    // Keep the existing processor's single-flight lock until its await ends.
    // Clearing _isProcessing here could launch a second UCI queue on off/on.
    await _cancelCurrentEvaluation();
  }

  /// Cancel evaluations only for a specific owner (provider instance).
  /// This allows providers to cancel their own jobs without affecting others.
  Future<void> cancelEvaluationsForOwner(String ownerId) async {
    if (_logStockfishJobs) {
      debugPrint('🛑 STOCKFISH: Cancelling evaluations for owner: $ownerId');
    }

    // Cancel current job if it belongs to this owner
    if (_currentJob?.ownerId == ownerId) {
      if (_logStockfishJobs) {
        debugPrint('🛑 STOCKFISH: Cancelling current job for owner: $ownerId');
      }
      await _cancelCurrentEvaluation();
    }

    // Remove pending jobs for this owner
    final jobsToRemove = <_EvalJob>[];
    for (final job in _jobQueue) {
      if (job.ownerId == ownerId) {
        jobsToRemove.add(job);
        _pendingJobs.remove(job.key);
        if (!job.completer.isCompleted) {
          job.completer.complete(
            EnhancedCloudEval(
              fen: job.fen,
              knodes: 0,
              depth: 0,
              pvs: [Pv(moves: '', cp: 0, mate: 0)],
              isCancelled: true,
              requestedMultiPv: job.multiPV,
            ),
          );
        }
      }
    }

    for (final job in jobsToRemove) {
      _jobQueue.remove(job);
    }

    if (jobsToRemove.isNotEmpty) {
      if (_logStockfishJobs) {
        debugPrint(
          '🛑 STOCKFISH: Removed ${jobsToRemove.length} pending jobs for owner: $ownerId',
        );
      }
    }
  }

  Future<void> _processQueue() async {
    if (_isProcessing || _jobQueue.isEmpty) return;
    if (_isLocalEngineUnavailable) {
      _completeQueuedJobsAsCancelled();
      return;
    }

    _isProcessing = true;
    final myGeneration = _queueGeneration;
    if (_logStockfishJobs) {
      debugPrint(
        '🏭 QUEUE PROCESSOR: Starting, ${_jobQueue.length} jobs in queue',
      );
    }

    try {
      while (_jobQueue.isNotEmpty) {
        // If cancelAllEvaluations was called, this generation is stale — exit.
        if (_queueGeneration != myGeneration) {
          if (_logStockfishJobs) {
            debugPrint(
              '🛑 QUEUE PROCESSOR: Generation changed, exiting stale loop',
            );
          }
          return;
        }
        final job = _jobQueue.removeAt(0);
        _currentJob = job;
        if (_logStockfishJobs) {
          debugPrint(
            '⚙️ PROCESSING: ${job.fen} (${_jobQueue.length} remaining)',
          );
        }
        try {
          await _processCurrentJob();
        } catch (e, st) {
          debugPrint('❌ QUEUE PROCESSOR: Job failed for ${job.fen}: $e');
          debugPrint('$st');
          if (_isLocalEngineUnavailable) {
            _completeQueuedJobsAsCancelled();
          } else {
            await _resetEngineAfterFailure();
          }
        } finally {
          _pendingJobs.remove(job.key);
          _currentJob = null;
        }
      }
    } catch (e, st) {
      // This is the final boundary for the detached queue processor. Cleanup
      // can itself fail on a heavily loaded machine or a dying child process;
      // settle every caller with the existing degraded result instead of
      // leaking an unhandled asynchronous exception into Flutter's root zone.
      debugPrint('❌ QUEUE PROCESSOR: Recovery failed: $e');
      debugPrint('$st');
      final currentJob = _currentJob;
      if (currentJob != null && !currentJob.completer.isCompleted) {
        currentJob.completer.complete(
          _cancelledEval(currentJob.fen, requestedMultiPv: currentJob.multiPV),
        );
      }
      _completeQueuedJobsAsCancelled();
    } finally {
      _isProcessing = false;
      if (_jobQueue.isNotEmpty) {
        debugPrint(
          '⚠️ QUEUE PROCESSOR: Aborted with ${_jobQueue.length} pending jobs',
        );
      } else {
        if (_logStockfishJobs) {
          debugPrint('✅ QUEUE PROCESSOR: All jobs complete');
        }
      }
    }
  }

  Future<void> _processCurrentJob() async {
    if (_currentJob == null) return;

    final job = _currentJob!;
    final fen = job.fen;
    final depth = job.depth;
    final searchDuration = job.searchDuration;
    final maxDepth = job.maxDepth;
    final infiniteSearch = job.infiniteSearch;
    final multiPV = job.multiPV;
    final onDepthUpdate = job.onDepthUpdate;
    final completer = job.completer;
    ValueListenable<StockfishState>? watchedEngineState;
    VoidCallback? engineStateListener;

    try {
      // Ensure engine is ready and reset for fresh search
      if (job.isRequestCurrent?.call() == false) {
        completer.complete(_cancelledEval(fen, requestedMultiPv: multiPV));
        return;
      }
      await _ensureEngineReady();
      if (_currentJob != job || completer.isCompleted) return;
      if (job.isRequestCurrent?.call() == false) {
        completer.complete(_cancelledEval(fen, requestedMultiPv: multiPV));
        return;
      }
      await _softResetEngine();

      // Validate request ownership after each readiness boundary.
      if (_currentJob != job || completer.isCompleted) return;
      if (job.isRequestCurrent?.call() == false) {
        completer.complete(_cancelledEval(fen, requestedMultiPv: multiPV));
        return;
      }

      // Guard: engine must be non-null and ready after initialization.
      // After forceRecovery the engine may still be null if init timed out.
      if (_engine == null) {
        throw StateError(
          'Engine is null after _ensureEngineReady — init likely timed out',
        );
      }

      final List<Pv> pvs = [];
      final completeBatch = CompletePvBatch<Pv>(multiPV);
      int knodes = 0;
      int finalDepth = 0;
      bool evaluationComplete = false;
      var searchFailed = false;
      int lastPvUpdateDepthReported = 0;
      String lastPvSnapshotSignature = '';
      DateTime?
      lastInfoReceived; // Track when we last received info from engine

      final isDynamicSearch = searchDuration != null;
      if (_logStockfishJobs) {
        debugPrint(
          '🔍 STOCKFISH: Analyzing $fen ${infiniteSearch
              ? "(infinite)"
              : isDynamicSearch
              ? "(dynamic ${searchDuration.inSeconds}s)"
              : "(depth $depth)"}',
        );
      }

      void failClosedEngine() {
        if (_currentJob != job || completer.isCompleted) return;
        searchFailed = true;
        _searchHasStarted = false;
        completer.complete(_cancelledEval(fen, requestedMultiPv: multiPV));
      }

      watchedEngineState = _engine!.state;
      engineStateListener = () {
        final value = watchedEngineState!.value;
        if (value == StockfishState.error || value == StockfishState.disposed) {
          failClosedEngine();
        }
      };
      watchedEngineState.addListener(engineStateListener);
      void handleEngineLine(String line) {
        // Check if this is still the current job
        if (_currentJob != job ||
            completer.isCompleted ||
            job.isRequestCurrent?.call() == false) {
          return;
        }
        line = line.trim();

        // Track that we received data from engine
        lastInfoReceived = DateTime.now();

        // TEMPO-01-COMMENT
        // debugPrint('🟢 STOCKFISH STDOUT: $line');
        // Parse info lines for analysis data
        if (line.startsWith('info depth')) {
          final depthMatch = _infoDepthPattern.firstMatch(line);
          final knodesMatch = _infoNodesPattern.firstMatch(line);

          if (depthMatch != null) {
            final currentDepth = int.parse(depthMatch.group(1)!);
            final int currentKnodes =
                knodesMatch != null
                    ? (int.parse(knodesMatch.group(1)!) / 1000).round()
                    : 0;

            if (currentDepth > finalDepth) {
              finalDepth = currentDepth;
            }

            if (onDepthUpdate != null) {
              onDepthUpdate(finalDepth, currentKnodes);
            }
          }

          if (knodesMatch != null) {
            knodes = (int.parse(knodesMatch.group(1)!) / 1000).round();
          }

          // Parse score and moves for the principal variation
          final pvMatch = _infoPvPattern.firstMatch(line);
          if (pvMatch != null) {
            final moves = pvMatch.group(1)!.trim();

            var multipvIndex = 1;
            final multipvMatch = _infoMultiPvPattern.firstMatch(line);
            if (multipvMatch != null) {
              multipvIndex = int.parse(multipvMatch.group(1)!);
            }

            if (multipvIndex < 1 || multipvIndex > multiPV) return;
            while (pvs.length < multipvIndex) {
              pvs.add(Pv(moves: '', cp: 0));
            }

            // Parse score (either cp or mate)
            final cpMatch = _infoScoreCpPattern.firstMatch(line);
            final mateMatch = _infoScoreMatePattern.firstMatch(line);

            if (cpMatch != null) {
              final cp = int.parse(cpMatch.group(1)!);
              // Raw Stockfish info lines are from side-to-move perspective.
              final pv = Pv(
                moves: moves,
                cp: cp,
                isMate: false,
                whitePerspective: false,
              );
              pvs[multipvIndex - 1] = pv;
            } else if (mateMatch != null) {
              final mate = int.parse(mateMatch.group(1)!);
              final cp = mate.sign * 100000; // Convert mate to large cp value
              // Raw Stockfish info lines are from side-to-move perspective.
              final pv = Pv(
                moves: moves,
                cp: cp,
                isMate: true,
                mate: mate,
                whitePerspective: false,
              );
              pvs[multipvIndex - 1] = pv;
            }

            if (job.completePvBatches) {
              if ((cpMatch == null && mateMatch == null) ||
                  line.contains("lowerbound") ||
                  line.contains("upperbound")) {
                return;
              }
              final batch = completeBatch.add(
                rank: multipvIndex,
                depth: int.parse(depthMatch!.group(1)!),
                value: pvs[multipvIndex - 1],
              );
              if (batch != null) {
                job.onPvUpdate?.call(batch, completeBatch.depth);
              }
              return;
            }

            // Emit PV snapshot after parsing actual PV data.
            // CRITICAL: This must be inside the pvMatch block so that
            // non-PV info lines (currmove, stats) don't consume
            // lastPvUpdateDepthReported — which would prevent the real
            // PV lines at the same depth from being emitted.
            if (job.onPvUpdate != null) {
              final snapshot = pvs
                  .where((pv) => pv.moves.isNotEmpty)
                  .toList(growable: false);
              if (snapshot.isNotEmpty) {
                final snapshotSignature = snapshot
                    .map((pv) => '${pv.cp}|${pv.mate}|${pv.moves}')
                    .join('||');
                final depthAdvanced = finalDepth > lastPvUpdateDepthReported;
                final changedAtSameDepth =
                    finalDepth == lastPvUpdateDepthReported &&
                    snapshotSignature != lastPvSnapshotSignature;
                if (!depthAdvanced && !changedAtSameDepth) {
                  return;
                }
                try {
                  job.onPvUpdate!(snapshot, finalDepth);
                  lastPvUpdateDepthReported = finalDepth;
                  lastPvSnapshotSignature = snapshotSignature;
                } catch (_) {
                  // Ignore callback errors
                }
              }
            }
          }
        }

        // When analysis is complete
        if (line.startsWith('bestmove') && !evaluationComplete) {
          _searchHasStarted = false;
          evaluationComplete = true;
          final filteredPvs =
              job.completePvBatches
                  ? completeBatch.lines
                  : pvs
                      .where((pv) => pv.moves.isNotEmpty)
                      .toList(growable: false);
          if (job.completePvBatches) finalDepth = completeBatch.depth;

          // CRITICAL: Check if depth is 0 (no info lines parsed)
          if (finalDepth == 0) {
            if (filteredPvs.isNotEmpty) {
              debugPrint(
                '⚠️ BESTMOVE without info depth - setting fallback depth',
              );
              // Fallback to at least the minimum report depth to avoid UI getting stuck
              final minimum = EngineSearchProgress.minReportDepth;
              finalDepth = depth < minimum ? minimum : depth;
            } else {
              debugPrint(
                '❌ CRITICAL: Stockfish returned NO depth info AND NO PVs for $fen',
              );
              debugPrint(
                '   Requested: ${isDynamicSearch ? "dynamic ${searchDuration.inSeconds}s" : "depth $depth"}',
              );
              debugPrint('   Last UCI line: $line');
              debugPrint(
                '   This might be an invalid position or engine error',
              );
            }
          }

          if (_logStockfishJobs) {
            debugPrint(
              '♟️ STOCKFISH RAW PVs (@depth=$finalDepth): ${filteredPvs.map((pv) => pv.moves).join(' | ')}',
            );
          }
          final normalizedPvs = _normalizeToWhitePerspective(filteredPvs, fen);

          if (_logStockfishJobs) {
            debugPrint(
              '✅ STOCKFISH COMPLETE: depth=$finalDepth, pvs=${filteredPvs.length}, knodes=$knodes',
            );
          }
          if (filteredPvs.isEmpty) {
            debugPrint('⚠️ WARNING: No PVs found for $fen');
          } else {
            if (_logStockfishJobs) {
              debugPrint(
                '   Best move: ${filteredPvs[0].moves.split(' ').first}, cp=${filteredPvs[0].cp}',
              );
            }
          }

          if (onDepthUpdate != null && finalDepth > 0) {
            onDepthUpdate(finalDepth, knodes);
          }

          final result = EnhancedCloudEval(
            fen: fen,
            knodes: knodes,
            depth: finalDepth,
            pvs: normalizedPvs.isEmpty ? [Pv(moves: '', cp: 0)] : normalizedPvs,
            isCancelled: false,
            requestedMultiPv: job.multiPV,
          );
          if (!completer.isCompleted) {
            _previousJobCompleted = true;
            completer.complete(result);
            _currentSubscription?.cancel();
            _currentSubscription = null;
          }
        }
      }

      _currentSubscription = _engine!.stdout.listen(
        handleEngineLine,
        onError: (Object error, StackTrace stack) => failClosedEngine(),
        onDone: failClosedEngine,
      );

      try {
        // PERFORMANCE FIX: Removed 'ucinewgame' - it clears hash before EVERY position
        // This was causing depth 0 bugs and killing performance
        // The working commit (a85edea1a0ded3f1772efb3baf1756c793c054b0) didn't use ucinewgame
        // Stockfish is smart enough to handle position changes without clearing hash

        // Initialize stall detection baseline BEFORE sending go command.
        // Without this, if the engine produces zero output (common on Android
        // after rapid cancel/restart), lastInfoReceived stays null and the
        // stall detector never fires — leaving the UI stuck.
        lastInfoReceived = DateTime.now();

        _searchHasStarted = true;
        _engine!.stdin = 'setoption name MultiPV value $multiPV';
        _engine!.stdin = 'position fen $fen';

        if (infiniteSearch) {
          if (_logStockfishJobs) {
            debugPrint('   → Sending: MultiPV $multiPV, infinite');
          }
          _engine!.stdin = 'go infinite';
        } else if (isDynamicSearch) {
          final moveTimeMs = searchDuration.inMilliseconds;
          if (_logStockfishJobs) {
            debugPrint(
              '   → Sending: MultiPV $multiPV, movetime ${moveTimeMs}ms${maxDepth != null ? ", depth $maxDepth" : ""}',
            );
          }
          if (maxDepth != null) {
            _engine!.stdin = stockfishReportGoCommand(
              depth: depth,
              searchDuration: searchDuration,
              maxDepth: maxDepth,
              maxNodes: job.maxNodes,
            );
          } else {
            _engine!.stdin = stockfishReportGoCommand(
              depth: depth,
              searchDuration: searchDuration,
              maxNodes: job.maxNodes,
            );
          }
        } else {
          if (_logStockfishJobs) {
            debugPrint('   → Sending: MultiPV $multiPV, depth $depth');
          }
          _engine!.stdin = stockfishReportGoCommand(
            depth: depth,
            maxNodes: job.maxNodes,
          );
        }
      } catch (e) {
        debugPrint('❌ ERROR sending commands to Stockfish: $e');
        if (!completer.isCompleted) {
          final errorResult = EnhancedCloudEval(
            fen: fen,
            knodes: 0,
            depth: 0,
            pvs: [Pv(moves: '', cp: 0)],
            isCancelled: false,
            requestedMultiPv: job.multiPV,
          );
          completer.complete(errorResult);
        }
        rethrow;
      }

      // Add a safety timeout to prevent indefinite hanging
      // Calculate timeout based on search parameters
      Duration safetyTimeout;
      if (isDynamicSearch) {
        // For dynamic search, add 1 second buffer to the search duration
        safetyTimeout = searchDuration + const Duration(seconds: 1);
      } else {
        // Deep searches with multiPV take exponentially longer per depth level.
        // depth 15: ~10s, depth 20: ~30s, depth 25: ~60s, depth 40: ~300s, depth 50+: ~600s
        final timeoutSeconds =
            depth <= 15 ? 15 : (depth <= 20 ? 60 : (depth <= 40 ? 300 : 600));
        safetyTimeout = Duration(seconds: timeoutSeconds);
      }

      // Also add a stall detection mechanism
      Timer? stallDetector;

      // At high depths with multiPV, a single depth level can take 5-10+ seconds
      // with no intermediate output. Scale the stall threshold accordingly.
      final stallThreshold = Duration(
        milliseconds: depth <= 20 ? 1200 : (depth <= 40 ? 3500 : 8000),
      );

      // A quiet/deep infinite search is not a stalled finite request.
      if (!infiniteSearch) {
        stallDetector = Timer.periodic(const Duration(milliseconds: 500), (_) {
          if (_currentJob != job || completer.isCompleted) return;
          if (lastInfoReceived != null) {
            final timeSinceLastInfo = DateTime.now().difference(
              lastInfoReceived!,
            );
            if (timeSinceLastInfo > stallThreshold) {
              debugPrint(
                '⚠️ STOCKFISH STALL DETECTED: No response for ${timeSinceLastInfo.inSeconds}s',
              );
              stallDetector?.cancel();

              // Force completion with current best results
              if (!completer.isCompleted) {
                searchFailed = true;
                completer.complete(
                  _cancelledEval(fen, requestedMultiPv: multiPV),
                );
                debugPrint('⚠️ STOCKFISH: Forced completion due to stall');

                // Try to reset the engine
                try {
                  _engine?.stdin = 'stop';
                } catch (_) {}
              }
            }
          }
        });
      }

      // Wait for the completer with timeout
      try {
        await (infiniteSearch
            ? completer.future
            : completer.future.timeout(
              safetyTimeout,
              onTimeout: () async {
                if (_currentJob != job) return completer.future;
                searchFailed = true;
                debugPrint(
                  '⚠️ STOCKFISH TIMEOUT: Evaluation took too long (${safetyTimeout.inSeconds}s)',
                );
                stallDetector?.cancel();

                // A timed-out search is not authoritative, even with partial PVs.
                final result = _cancelledEval(fen, requestedMultiPv: multiPV);

                // Try to stop the engine
                try {
                  _engine?.stdin = 'stop';
                } catch (_) {}

                if (!completer.isCompleted) {
                  completer.complete(
                    _cancelledEval(fen, requestedMultiPv: multiPV),
                  );
                  final sub = _currentSubscription;
                  _currentSubscription = null;
                  if (sub != null) {
                    unawaited(sub.cancel());
                  }
                }
                return result;
              },
            ));
        if (searchFailed) throw StateError("Stockfish search timed out");
      } finally {
        stallDetector?.cancel();
      }
    } catch (e, st) {
      debugPrint('❌ STOCKFISH: Failed to process job for $fen: $e');
      debugPrint('$st');
      if (!completer.isCompleted) {
        // Local analysis is optional. A failed engine must degrade to the
        // existing cancelled result, not turn a slow machine into an app-level
        // asynchronous error. The queue still receives the rethrow below and
        // performs its normal reset/retry bookkeeping.
        completer.complete(_cancelledEval(fen, requestedMultiPv: job.multiPV));
      }
      rethrow;
    } finally {
      final listener = engineStateListener;
      if (listener != null) watchedEngineState?.removeListener(listener);
    }
  }

  List<Pv> _normalizeToWhitePerspective(List<Pv> pvs, String fen) {
    return normalizeStockfishPvsToWhitePerspective(pvs, fen);
  }

  Future<void> _waitUntilReady({
    Duration timeout = const Duration(
      seconds: 3,
    ), // Slightly longer timeout for Android
  }) async {
    if (_engine == null) {
      throw StateError('Stockfish engine is not initialized');
    }
    final engine = _engine!;

    // Check for error or disposed state immediately
    final currentState = engine.state.value;
    if (currentState == StockfishState.error) {
      if (Stockfish.desktopEngineUnavailable) {
        throw StockfishUnavailableException(
          'No Stockfish binary found on this machine',
        );
      }
      throw StateError('Stockfish engine is in error state');
    }
    if (currentState == StockfishState.disposed) {
      throw StateError('Stockfish engine was disposed');
    }

    if (currentState == StockfishState.ready) {
      await _configureEngineForAnalysis();
      return;
    }

    final completer = Completer<void>();
    late VoidCallback listener;
    late final Timer timer;

    listener = () {
      final state = engine.state.value;
      if (completer.isCompleted) return;

      if (state == StockfishState.ready) {
        completer.complete();
      } else if (state == StockfishState.error) {
        if (Stockfish.desktopEngineUnavailable) {
          completer.completeError(
            StockfishUnavailableException(
              'No Stockfish binary found on this machine',
            ),
          );
          return;
        }
        completer.completeError(StateError('Stockfish entered error state'));
      } else if (state == StockfishState.disposed) {
        completer.completeError(StateError('Stockfish was disposed'));
      }
    };

    // Mobile keeps its existing FFI-tuned policy. Desktop cold starts spawn
    // an external process and may need to extract an 80 MB binary before a
    // Windows antivirus scan and UCI handshake (CHESSEVER-158).
    final effectiveTimeout = stockfishReadyTimeout(
      requested: timeout,
      isAndroid: _isAndroid,
      isDesktop: _isDesktop,
    );

    timer = Timer(effectiveTimeout, () {
      if (!completer.isCompleted) {
        final state = engine.state.value;
        completer.completeError(
          TimeoutException(
            'Stockfish did not become ready within ${effectiveTimeout.inMilliseconds}ms (current state: $state)',
          ),
        );
      }
    });

    engine.state.addListener(listener);
    // Close the check-then-listen race: the engine may have become ready after
    // the initial state read but before listener registration.
    listener();

    try {
      await completer.future;
      await _configureEngineForAnalysis();
    } finally {
      timer.cancel();
      try {
        engine.state.removeListener(listener);
      } catch (_) {}
    }
  }

  /// Acquires the instance lock, ensuring only one operation can create/dispose engine at a time.
  /// Returns a function to release the lock when done.
  Future<void Function()> _acquireInstanceLock() async {
    // Wait for any existing lock to be released
    while (_instanceLock != null && !_instanceLock!.isCompleted) {
      debugPrint('🔒 STOCKFISH: Waiting for instance lock...');
      try {
        if (_isDesktop) {
          // A desktop cold start is bounded by _waitUntilReady. Do not steal
          // its lock while process extraction/spawn is legitimately pending.
          await _instanceLock!.future;
        } else {
          await _instanceLock!.future.timeout(const Duration(seconds: 10));
        }
      } catch (e) {
        debugPrint('⚠️ STOCKFISH: Instance lock wait timeout: $e');
        // Force release stale lock
        _instanceLock = null;
      }
    }

    // Acquire the lock
    final acquiredLock = Completer<void>();
    _instanceLock = acquiredLock;
    debugPrint('🔒 STOCKFISH: Instance lock acquired');

    return () {
      if (!acquiredLock.isCompleted) {
        acquiredLock.complete();
        debugPrint('🔓 STOCKFISH: Instance lock released');
      }
      if (identical(_instanceLock, acquiredLock)) {
        _instanceLock = null;
      }
    };
  }

  /// Safely disposes the current engine with proper cleanup timing.
  Future<void> _safeDisposeEngine() async {
    if (_engine == null) return;

    final engine = _engine!;

    debugPrint('🧹 STOCKFISH: Disposing engine (state: ${engine.state.value})');

    // Cancel any active subscription first
    try {
      await _currentSubscription?.cancel();
    } catch (_) {}
    _currentSubscription = null;

    // Send stop/quit to the engine regardless of its state so the native
    // process has a chance to exit cleanly.  On Android the native library
    // holds a global lock even while still starting up, so we must signal
    // quit even if the engine is not yet in the "ready" state.
    try {
      engine.stdin = 'stop';
      engine.stdin = 'quit';
      // Give engine time to process quit command
      await Future.delayed(const Duration(milliseconds: 100));
    } catch (e) {
      // If stdin throws (engine not accepting commands yet), fall back to FFI
      unawaited(rawStockfishStdin('stop'));
      unawaited(rawStockfishStdin('quit'));
      await Future.delayed(const Duration(milliseconds: 100));
      debugPrint('⚠️ STOCKFISH: Could not send quit via stdin: $e');
    }

    // Dispose the engine
    try {
      engine.dispose();
    } catch (e) {
      debugPrint(
        '⚠️ STOCKFISH: Dispose error (expected on some platforms): $e',
      );
    }

    final terminated = await _waitForEngineTermination(engine);
    debugPrint(
      terminated
          ? '✅ STOCKFISH: Engine termination confirmed'
          : '⚠️ STOCKFISH: Engine termination not confirmed; proceeding with Dart-side teardown',
    );

    if (identical(_engine, engine)) {
      _engine = null;
    }
    _lastDisposeTime = DateTime.now();

    // CRITICAL: Wait for native cleanup based on platform
    // Android's native Stockfish library is very strict about single instances
    final waitTime = _minDisposalWait;
    debugPrint(
      '⏳ STOCKFISH: Waiting ${waitTime.inMilliseconds}ms for native cleanup...',
    );
    await Future.delayed(waitTime);

    debugPrint('✅ STOCKFISH: Engine disposed and cleanup complete');
  }

  Future<bool> _waitForEngineTermination(Stockfish engine) async {
    final currentState = engine.state.value;
    if (currentState == StockfishState.disposed ||
        currentState == StockfishState.error) {
      return true;
    }

    final completer = Completer<bool>();
    late VoidCallback listener;
    late final Timer timer;

    listener = () {
      final nextState = engine.state.value;
      if (nextState == StockfishState.disposed ||
          nextState == StockfishState.error) {
        if (!completer.isCompleted) {
          completer.complete(true);
        }
      }
    };

    engine.state.addListener(listener);
    timer = Timer(
      _isAndroid ? const Duration(seconds: 3) : const Duration(seconds: 2),
      () {
        if (!completer.isCompleted) {
          completer.complete(false);
        }
      },
    );

    try {
      return await completer.future;
    } finally {
      timer.cancel();
      try {
        engine.state.removeListener(listener);
      } catch (_) {}
    }
  }

  /// Creates a new engine instance with proper timing.
  Future<Stockfish> _createEngineInstance() async {
    // Ensure minimum time has passed since last disposal
    if (_lastDisposeTime != null) {
      final timeSinceDispose = DateTime.now().difference(_lastDisposeTime!);
      final minWait = _minDisposalWait;
      if (timeSinceDispose < minWait) {
        final remainingWait = minWait - timeSinceDispose;
        debugPrint(
          '⏳ STOCKFISH: Waiting ${remainingWait.inMilliseconds}ms before creating new instance...',
        );
        await Future.delayed(remainingWait);
      }
    }

    debugPrint('🆕 STOCKFISH: Creating new engine instance...');
    final engine = Stockfish();
    debugPrint('✅ STOCKFISH: New engine instance created');
    return engine;
  }

  Future<void> _ensureEngineReady() async {
    final recovery = _engineRecoveryCompleter;
    if (recovery != null) await recovery.future;
    final lifecycleGeneration = _engineLifecycleGeneration;
    if (_isLocalEngineUnavailable) {
      throw StockfishUnavailableException(
        'Local Stockfish engine is unavailable',
      );
    }

    // If another call is already initializing, wait for it
    if (_isInitializing && _initCompleter != null) {
      debugPrint('🔒 STOCKFISH: Waiting for ongoing initialization...');
      try {
        if (_isDesktop) {
          // Share the in-flight desktop startup instead of racing it with a
          // second engine instance after the old 10-second coordination cap.
          await _initCompleter!.future;
        } else {
          await _initCompleter!.future.timeout(const Duration(seconds: 10));
        }
        _throwIfEngineInitializationWasSuperseded(lifecycleGeneration);
        if (_engine != null && _engine!.state.value == StockfishState.ready) {
          return;
        }
      } catch (e) {
        debugPrint('⚠️ STOCKFISH: Init wait failed: $e');
      }
    }

    // Check if engine is already ready
    if (_engine != null && _engine!.state.value == StockfishState.ready) {
      await _configureEngineForAnalysis();
      return;
    }

    // Acquire initialization lock
    _isInitializing = true;
    final initialization = guardedStockfishInitializationCompleter();
    _initCompleter = initialization;

    // Acquire global instance lock for thread-safety
    final releaseLock = await _acquireInstanceLock();

    int attempt = 0;
    final maxAttempts = _isAndroid ? 7 : 3;

    try {
      _throwIfEngineInitializationWasSuperseded(lifecycleGeneration);
      while (true) {
        if (_isLocalEngineUnavailable) {
          throw StockfishUnavailableException(
            'Local Stockfish engine is unavailable',
          );
        }
        attempt++;
        try {
          // Force reset if engine is in error state or disposed
          if (_engine == null ||
              _engine!.state.value == StockfishState.error ||
              _engine!.state.value == StockfishState.disposed) {
            debugPrint(
              '🔄 STOCKFISH: Reinitializing engine (state: ${_engine?.state.value}, attempt: $attempt/$maxAttempts)',
            );

            // Properly dispose old engine first with platform-specific timing
            if (_engine != null) {
              await _safeDisposeEngine();
            }

            // Create new engine instance with proper timing
            final engine = await _createEngineInstance();
            if (lifecycleGeneration != _engineLifecycleGeneration) {
              engine.dispose();
              throw const _StockfishInitializationSuperseded();
            }
            _engine = engine;
            if (Stockfish.desktopEngineUnavailable) {
              throw StockfishUnavailableException(
                'No Stockfish binary found on this machine',
              );
            }
          }

          await _waitUntilReady();
          _throwIfEngineInitializationWasSuperseded(lifecycleGeneration);
          if (!initialization.isCompleted) initialization.complete();
          return;
        } catch (e, st) {
          if (e is _StockfishInitializationSuperseded) rethrow;
          debugPrint(
            '⚠️ STOCKFISH INIT: Engine not ready (attempt $attempt/$maxAttempts) – $e',
          );
          debugPrint('$st');

          if (e is StockfishUnavailableException ||
              Stockfish.desktopEngineUnavailable) {
            _markLocalEngineUnavailable(e);
            if (!initialization.isCompleted) {
              initialization.completeError(e, st);
            }
            rethrow;
          }

          final isMultipleInstanceError = e.toString().contains(
            'Multiple instances',
          );

          if (isMultipleInstanceError) {
            debugPrint(
              '🔄 STOCKFISH: Multiple instance error detected, forcing native quit',
            );
            // The native engine is still alive (Dart reference may be null).
            // Send "quit" directly via FFI so the native process can shut down
            // before we attempt to create a fresh instance.
            unawaited(rawStockfishStdin('stop'));
            unawaited(rawStockfishStdin('quit'));

            if (_engine != null) {
              final existingEngine = _engine!;
              final terminated = await _waitForEngineTermination(
                existingEngine,
              );
              if (terminated && identical(_engine, existingEngine)) {
                _engine = null;
              }
            }
            _lastDisposeTime = DateTime.now();

            // Aggressive back-off: give the native layer enough time to exit.
            // Waits: 1200 ms, 1600 ms, 2000 ms, 2400 ms, 2800 ms, 3200 ms, …
            final waitMs = 1200 + (attempt * 400);
            debugPrint('⏳ STOCKFISH: Waiting ${waitMs}ms before retry...');
            await Future.delayed(Duration(milliseconds: waitMs));
          } else {
            // Other errors - use standard reset
            await _resetEngineAfterFailure();
            await Future.delayed(Duration(milliseconds: 200 * attempt));
          }

          // Give up after max attempts
          if (attempt >= maxAttempts) {
            debugPrint(
              '❌ STOCKFISH: Max attempts ($maxAttempts) reached, giving up',
            );
            if (!initialization.isCompleted) {
              initialization.completeError(e, st);
            }
            rethrow;
          }
        }
      }
    } finally {
      if (lifecycleGeneration == _engineLifecycleGeneration) {
        _isInitializing = false;
      }
      releaseLock();
    }
  }

  void _throwIfEngineInitializationWasSuperseded(int generation) {
    if (generation != _engineLifecycleGeneration) {
      throw const _StockfishInitializationSuperseded();
    }
  }

  Future<void> _configureEngineForAnalysis() async {
    if (_engine == null) return;
    // CRITICAL: Configure Stockfish for analysis (not tablebase lookup)
    // Disable tablebase probing to force actual search with depth progression
    try {
      _engine!.stdin = 'setoption name SyzygyProbeLimit value 0';
      _engine!.stdin = 'setoption name UCI_AnalyseMode value true';
      debugPrint(
        '✅ Stockfish configured: Tablebases disabled for progressive search',
      );
    } catch (e) {
      debugPrint('⚠️ Could not configure Stockfish tablebases: $e');
    }
  }

  Future<void> _softResetEngine() async {
    if (_engine == null) return;

    // Only proceed if engine is in a valid state
    final state = _engine!.state.value;
    if (state != StockfishState.ready && state != StockfishState.starting) {
      debugPrint('⚠️ STOCKFISH: Soft reset skipped, engine state: $state');
      return;
    }

    await _currentSubscription?.cancel();
    _currentSubscription = null;

    // If the previous job completed normally (bestmove received), engine is
    // already idle — no need to send stop. This avoids unnecessary overhead.
    if (!_previousJobCompleted) {
      try {
        _engine!.stdin = 'stop';
        // Use the UCI isready/readyok handshake on ALL platforms to guarantee
        // the engine is truly idle before the next 'go' command. A fixed delay
        // is unreliable during rapid navigation (stop/go/stop/go).
        await _waitForReadyOk();
      } catch (e) {
        debugPrint('⚠️ STOCKFISH STOP FAILED: $e');
        return;
      }
    }

    // Mark that a new job is starting (not yet completed)
    _previousJobCompleted = false;

    // NOTE: We intentionally do NOT send 'ucinewgame', 'Clear Hash', or
    // 'isready' here. Per UCI protocol, ucinewgame is only needed between
    // different games — not between positions in the same analysis session.
    // Keeping the hash table intact lets Stockfish reuse transposition data
    // from prior searches, which significantly speeds up deepening.
  }

  Future<void> _waitForReadyOk() async {
    if (_engine == null) return;
    final completer = Completer<void>();
    late StreamSubscription<String> sub;
    sub = _engine!.stdout.listen((line) {
      if (line.trim() == 'readyok' && !completer.isCompleted) {
        completer.complete();
      }
    });
    try {
      _engine!.stdin = 'isready';
      final timeout =
          _isAndroid
              ? const Duration(milliseconds: 800)
              : const Duration(milliseconds: 500);
      await completer.future.timeout(timeout);
    } catch (e) {
      debugPrint('⚠️ STOCKFISH READY WAIT FAILED: $e');
    } finally {
      await sub.cancel();
    }
  }

  /// Cleanup for hot restart. Sends `stop` + `quit` directly via FFI
  /// (bypasses the Dart wrapper's state check) so the native engine exits
  /// and its isolate can be killed by the hot restart mechanism.
  void prepareForHotRestart() {
    _queueGeneration++;

    // Only attempt native cleanup if we actually created an engine instance.
    // This avoids expensive FFI lookups and potential hangs on hot-restart
    // when the engine was never used or already disposed.
    if (_engine != null || _lastDisposeTime != null) {
      unawaited(rawStockfishStdin('stop'));
      unawaited(rawStockfishStdin('quit'));
    }

    if (_currentJob != null && !_currentJob!.completer.isCompleted) {
      _currentJob!.completer.complete(
        EnhancedCloudEval(
          fen: _currentJob!.fen,
          knodes: 0,
          depth: 0,
          pvs: [Pv(moves: '', cp: 0, mate: 0)],
          isCancelled: true,
          requestedMultiPv: _currentJob!.multiPV,
        ),
      );
    }
    _currentJob = null;
    _currentSubscription?.cancel();
    _currentSubscription = null;

    for (final job in _jobQueue) {
      if (!job.completer.isCompleted) {
        job.completer.complete(
          EnhancedCloudEval(
            fen: job.fen,
            knodes: 0,
            depth: 0,
            pvs: [Pv(moves: '', cp: 0, mate: 0)],
            isCancelled: true,
            requestedMultiPv: job.multiPV,
          ),
        );
      }
    }
    _jobQueue.clear();
    _pendingJobs.clear();
    _isProcessing = false;
    _isInitializing = false;
    _initCompleter = null;
    _previousJobCompleted = true;

    if (_instanceLock != null && !_instanceLock!.isCompleted) {
      _instanceLock!.complete();
    }
    _instanceLock = null;

    // Don't call _engine!.dispose() (which also sends quit via the Dart
    // wrapper and can throw). The FFI quit above is sufficient.
    _engine = null;
    _lastDisposeTime = DateTime.now();
    _evaluationCache.clear();
  }

  void dispose() {
    // Complete current job synchronously — don't call async
    // _cancelCurrentEvaluation() since we're about to destroy the engine.
    if (_currentJob != null && !_currentJob!.completer.isCompleted) {
      _currentJob!.completer.complete(
        EnhancedCloudEval(
          fen: _currentJob!.fen,
          knodes: 0,
          depth: 0,
          pvs: [Pv(moves: '', cp: 0, mate: 0)],
          isCancelled: true,
          requestedMultiPv: _currentJob!.multiPV,
        ),
      );
    }
    _currentJob = null;
    // Don't await — engine is being destroyed, subscription will die with it.
    _currentSubscription?.cancel();
    _currentSubscription = null;

    // Complete all queued jobs as cancelled
    for (final job in _jobQueue) {
      if (!job.completer.isCompleted) {
        job.completer.complete(
          EnhancedCloudEval(
            fen: job.fen,
            knodes: 0,
            depth: 0,
            pvs: [Pv(moves: '', cp: 0, mate: 0)],
            isCancelled: true,
            requestedMultiPv: job.multiPV,
          ),
        );
      }
    }
    _jobQueue.clear();
    _pendingJobs.clear();
    _isProcessing = false;
    _queueGeneration++;
    _isInitializing = false;
    _initCompleter = null;
    _previousJobCompleted = true;

    // Release any pending instance lock
    if (_instanceLock != null && !_instanceLock!.isCompleted) {
      _instanceLock!.complete();
    }
    _instanceLock = null;

    // Dispose engine synchronously for dispose() call
    if (_engine != null) {
      try {
        _engine!.stdin = 'quit';
      } catch (_) {}
      try {
        _engine!.dispose();
      } catch (_) {}
      _engine = null;
      _lastDisposeTime = DateTime.now();
    }
    _evaluationCache.clear();
    debugPrint('🧹 STOCKFISH: Singleton disposed');
  }

  /// Async dispose with proper cleanup timing - use when you need to reinitialize afterwards.
  Future<void> disposeAsync() async {
    await _cancelCurrentEvaluation();
    _jobQueue.clear();
    _pendingJobs.clear();
    _isProcessing = false;
    _isInitializing = false;
    _initCompleter = null;

    // Release any pending instance lock
    if (_instanceLock != null && !_instanceLock!.isCompleted) {
      _instanceLock!.complete();
    }
    _instanceLock = null;

    // Use safe disposal with proper timing
    if (_engine != null) {
      await _safeDisposeEngine();
    }

    _evaluationCache.clear();
    debugPrint('🧹 STOCKFISH: Singleton disposed async');
  }

  Future<void> _resetEngineAfterFailure() async {
    debugPrint('🔄 STOCKFISH: Resetting engine after failure...');

    _searchHasStarted = false;
    // Cancel subscription first
    try {
      await _currentSubscription?.cancel();
    } catch (_) {}
    _currentSubscription = null;

    // Use safe disposal with platform-specific timing
    if (_engine != null) {
      await _safeDisposeEngine();
    } else {
      // Even if engine is null, record disposal time for proper timing
      _lastDisposeTime = DateTime.now();
    }

    debugPrint('✅ STOCKFISH: Engine reset complete');
  }

  /// Force recovery of the Stockfish engine when it's stuck or unresponsive.
  /// This will cancel all evaluations, dispose the current engine, and reinitialize.
  /// Use this when the engine is not responding and needs a hard reset.
  Future<void> forceRecovery() async {
    final ongoingRecovery = _engineRecoveryCompleter;
    if (ongoingRecovery != null) {
      await ongoingRecovery.future;
      return;
    }
    final recovery = Completer<void>();
    _engineRecoveryCompleter = recovery;
    debugPrint('🔧 STOCKFISH: Force recovery initiated...');
    try {
      _engineLifecycleGeneration += 1;
      _localEngineUnavailable = false;
      Stockfish.resetDesktopEngineAvailabilityForRetry();

      // Cancel everything first
      await cancelAllEvaluations();

      // Force dispose with proper timing
      if (_engine != null) {
        await _safeDisposeEngine();
      }

      // Clear initialization state
      _isInitializing = false;
      if (_initCompleter != null && !_initCompleter!.isCompleted) {
        _initCompleter!.future.ignore();
        _initCompleter!.completeError(StateError('Force recovery'));
      }
      _initCompleter = null;

      // Release instance lock if held
      if (_instanceLock != null && !_instanceLock!.isCompleted) {
        _instanceLock!.complete();
      }
      _instanceLock = null;

      // Extra wait time on Android to ensure native cleanup
      if (_isAndroid) {
        debugPrint('⏳ STOCKFISH: Extra recovery wait for Android...');
        await Future.delayed(const Duration(milliseconds: 500));
      }

      debugPrint(
        '✅ STOCKFISH: Force recovery complete, engine will reinitialize on next request',
      );
    } finally {
      if (!recovery.isCompleted) recovery.complete();
      if (identical(_engineRecoveryCompleter, recovery)) {
        _engineRecoveryCompleter = null;
      }
    }
  }

  /// Check if the engine is currently in a healthy state
  bool get isEngineHealthy {
    return _engine != null && _engine!.state.value == StockfishState.ready;
  }

  /// True when engine exists but is in a terminal/broken state.
  bool get requiresRecovery {
    final state = _engine?.state.value;
    return state == StockfishState.error || state == StockfishState.disposed;
  }

  /// Get the current engine state for debugging
  String get engineStateDebug {
    if (_engine == null) return 'null';
    return _engine!.state.value.toString();
  }

  void clearCache() {
    debugPrint("🧹 CLEARING STOCKFISH EVALUATION CACHE");
    _evaluationCache.clear();
  }

  /// Force clear cache for debugging perspective issues
  void clearCacheForDebugging() {
    debugPrint("🧹 FORCE CLEARING ALL EVALUATION CACHES FOR DEBUGGING");
    _evaluationCache.clear();
  }
}

class _EvalJob {
  _EvalJob(
    this.fen,
    this.depth,
    this.key,
    this.cacheKey,
    this.completer, {
    this.searchDuration,
    this.maxDepth,
    this.maxNodes,
    this.multiPV = 3,
    this.onDepthUpdate,
    this.onPvUpdate,
    this.isCurrentPosition = false,
    this.allowCache = true,
    this.ownerId,
    this.completePvBatches = false,
    this.infiniteSearch = false,
    this.isRequestCurrent,
  });

  final String fen;
  final int depth;
  final String key; // Job key (includes ownerId) - for deduplication per owner
  final String cacheKey; // Cache key (FEN-based only) - for shared cache lookup
  final Completer<EnhancedCloudEval> completer;
  final Duration? searchDuration;
  final int? maxDepth;
  final int? maxNodes;
  final int multiPV;
  final Function(int depth, int knodes)? onDepthUpdate;
  final Function(List<Pv> pvs, int depth)? onPvUpdate;
  final bool
  isCurrentPosition; // True if this is the user's currently viewed position
  final bool allowCache;
  final String? ownerId; // Owner ID for per-provider job isolation
  final bool completePvBatches;
  final bool infiniteSearch;
  final bool Function()? isRequestCurrent;
}
