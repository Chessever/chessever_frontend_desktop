import 'dart:async';

import 'package:dartchess/dartchess.dart';
import 'package:flutter/foundation.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';

import 'package:chessever/desktop/state/board_analysis_preferences.dart';
import 'package:chessever/desktop/state/play_help_modules.dart';
import 'package:chessever/providers/engine_settings_provider.dart';
import 'package:chessever/providers/live_stream_lifecycle_provider.dart';
import 'package:chessever/repository/eval/server_eval.dart';
import 'package:chessever/repository/lichess/cloud_eval/cloud_eval.dart';
import 'package:chessever/screens/chessboard/provider/stockfish_singleton.dart';

/// One principal variation, normalized to white perspective.
@immutable
class BoardPv {
  const BoardPv({
    required this.evaluation,
    required this.mate,
    required this.moves,
  });

  /// Pawn-units, white-perspective. ±10 for mate scores so the bar pegs.
  final double evaluation;

  /// Moves to mate, white-perspective; null when not a mate line.
  final int? mate;

  /// Space-separated UCI moves of the principal variation.
  final String moves;

  @override
  bool operator ==(Object other) {
    return identical(this, other) ||
        other is BoardPv &&
            other.evaluation == evaluation &&
            other.mate == mate &&
            other.moves == moves;
  }

  @override
  int get hashCode => Object.hash(evaluation, mate, moves);
}

/// White-perspective evaluation snapshot for the active board position.
///
/// Carries up to `multiPV` lines so the desktop chrome can render every
/// principal variation, not just the best one. The first-PV convenience
/// getters keep `EvaluationBarWidget` and the legacy single-line `EnginePanel`
/// working without changes.
@immutable
class BoardEvalState {
  const BoardEvalState({
    required this.pvs,
    required this.isEvaluating,
    required this.depth,
    this.evaluationOverride,
    this.mateOverride,
    this.statusText,
  });

  /// Initial state — no evaluation yet, search just started.
  const BoardEvalState.evaluating()
    : pvs = const <BoardPv>[],
      isEvaluating = true,
      depth = 0,
      evaluationOverride = null,
      mateOverride = null,
      statusText = null;

  const BoardEvalState.terminal({
    required double evaluation,
    required this.statusText,
    int? mate,
  }) : pvs = const <BoardPv>[],
       isEvaluating = false,
       depth = 0,
       evaluationOverride = evaluation,
       mateOverride = mate;

  final List<BoardPv> pvs;
  final bool isEvaluating;
  final int depth;
  final double? evaluationOverride;
  final int? mateOverride;
  final String? statusText;

  // Convenience getters used by the eval bar and the legacy engine panel.
  double? get evaluation =>
      evaluationOverride ?? (pvs.isEmpty ? null : pvs.first.evaluation);
  int? get mate => mateOverride ?? (pvs.isEmpty ? null : pvs.first.mate);
  String get pvMoves => pvs.isEmpty ? '' : pvs.first.moves;

  BoardEvalState copyWith({
    List<BoardPv>? pvs,
    bool? isEvaluating,
    int? depth,
    double? evaluationOverride,
    int? mateOverride,
    String? statusText,
    bool clearEvaluationOverride = false,
    bool clearMateOverride = false,
    bool clearStatusText = false,
  }) {
    return BoardEvalState(
      pvs: pvs ?? this.pvs,
      isEvaluating: isEvaluating ?? this.isEvaluating,
      depth: depth ?? this.depth,
      evaluationOverride:
          clearEvaluationOverride
              ? null
              : (evaluationOverride ?? this.evaluationOverride),
      mateOverride:
          clearMateOverride ? null : (mateOverride ?? this.mateOverride),
      statusText: clearStatusText ? null : (statusText ?? this.statusText),
    );
  }

  BoardEvalState applySearchUpdate({
    List<BoardPv>? pvs,
    required bool isEvaluating,
    required int depth,
    bool preserveExistingPvsOnDepthRegression = false,
  }) {
    final depthRegressed = depth < this.depth;
    return BoardEvalState(
      pvs:
          preserveExistingPvsOnDepthRegression &&
                  depthRegressed &&
                  this.pvs.isNotEmpty
              ? this.pvs
              : (pvs ?? this.pvs),
      isEvaluating: isEvaluating,
      depth: monotonicSearchDepth(current: this.depth, incoming: depth),
    );
  }
}

/// [primary] kept whole (trimmed to [desiredLines]); [extras] only fill the
/// slots primary does not have, skipping any line whose first move primary
/// already shows. This is deepest-wins for lines: a shallower source may add
/// missing lines, never replace a deeper source's line 1.
@visibleForTesting
List<BoardPv> mergeBoardPvs({
  required List<BoardPv> primary,
  required List<BoardPv> extras,
  required int desiredLines,
}) {
  final out = <BoardPv>[];
  final seenFirstMoves = <String>{};
  void offer(BoardPv pv) {
    if (out.length >= desiredLines) return;
    final moves = pv.moves.trim();
    final first = moves.isEmpty ? '' : moves.split(RegExp(r'\s+')).first;
    if (first.isEmpty || !seenFirstMoves.add(first)) return;
    out.add(pv);
  }

  for (final pv in primary) {
    offer(pv);
  }
  for (final pv in extras) {
    offer(pv);
  }
  return List<BoardPv>.unmodifiable(out);
}

/// The reading the previous position last showed, kept so the next position
/// can be seeded from the line that was actually played (contract rule 4)
/// instead of falling back to a cold depth-0 search. Panel-local display
/// caches die with their panel; this survives the provider change that a
/// new move causes.
({String fen, BoardEvalState state})? _lastBoardReading;

void _recordLastBoardReading(String fen, BoardEvalState state) {
  if (state.pvs.isEmpty || state.statusText != null) return;
  _lastBoardReading = (fen: fen, state: state);
}

@visibleForTesting
void resetLastBoardReadingForTest() {
  _lastBoardReading = null;
}

/// Continuity seed for [childFen]: when the move that led here was the first
/// move of a line [parent] showed for [parentFen], the child starts from
/// that line — its score, depth parent.depth - 1, the PV without its first
/// move — until something deeper arrives. Mate distances move one step
/// toward zero when the side that just moved is the mating side.
@visibleForTesting
BoardEvalState? seededChildBoardEval({
  required String parentFen,
  required BoardEvalState parent,
  required String childFen,
}) {
  if (parent.depth < 2 || parent.pvs.isEmpty) return null;
  try {
    final position = Chess.fromSetup(Setup.parseFen(parentFen));
    final childKey = liveEvalFenKey(childFen);
    for (final pv in parent.pvs) {
      final tokens = pv.moves
          .trim()
          .split(RegExp(r'\s+'))
          .where((token) => token.isNotEmpty)
          .toList(growable: false);
      if (tokens.isEmpty) continue;
      final spellings = <String>[tokens.first];
      final alternate = _alternateCastlingUci(tokens.first);
      if (alternate != null) spellings.add(alternate);
      for (final uci in spellings) {
        final move = Move.parse(uci);
        if (move == null || !position.isLegal(move)) continue;
        if (liveEvalFenKey(position.play(move).fen) != childKey) continue;
        var mate = pv.mate;
        if (mate != null && mate != 0) {
          final moverIsWhite = position.turn == Side.white;
          if (mate > 0 && moverIsWhite) {
            mate = mate - 1;
          } else if (mate < 0 && !moverIsWhite) {
            mate = mate + 1;
          }
        }
        return BoardEvalState(
          pvs: <BoardPv>[
            BoardPv(
              evaluation: pv.evaluation,
              mate: mate,
              moves: tokens.skip(1).join(' '),
            ),
          ],
          isEvaluating: true,
          depth: parent.depth - 1,
        );
      }
    }
  } catch (_) {
    return null;
  }
  return null;
}

/// The other spelling of a castling UCI (`e1g1` vs dartchess's `e1h1`).
String? _alternateCastlingUci(String uci) {
  const pairs = <String, String>{
    'e1h1': 'e1g1',
    'e1g1': 'e1h1',
    'e1a1': 'e1c1',
    'e1c1': 'e1a1',
    'e8h8': 'e8g8',
    'e8g8': 'e8h8',
    'e8a8': 'e8c8',
    'e8c8': 'e8a8',
  };
  return pairs[uci];
}

@visibleForTesting
int monotonicSearchDepth({required int current, required int incoming}) {
  return incoming > current ? incoming : current;
}

@visibleForTesting
BoardEvalState? terminalBoardEvalStateForFen(String fen) {
  if (fen.trim().isEmpty) return null;
  try {
    final position = Chess.fromSetup(Setup.parseFen(fen));
    if (!position.isGameOver) return null;

    if (position.isCheckmate) {
      final whiteWon = position.turn == Side.black;
      return BoardEvalState.terminal(
        evaluation: whiteWon ? 10.0 : -10.0,
        mate: 0,
        statusText: 'Checkmate',
      );
    }

    final statusText =
        position.isStalemate
            ? 'Draw by stalemate'
            : position.isInsufficientMaterial
            ? 'Draw by insufficient material'
            : position.halfmoves >= 100
            ? 'Draw by 50-move rule'
            : 'Game drawn';
    return BoardEvalState.terminal(evaluation: 0.0, statusText: statusText);
  } catch (_) {
    return null;
  }
}

class BoardEvalNotifier extends StateNotifier<BoardEvalState> {
  BoardEvalNotifier(
    this.ref,
    this.fen,
    this.config, {
    @visibleForTesting StockfishSingleton? stockfish,
    @visibleForTesting ServerEvalReader? serverReader,
  }) : _stockfish = stockfish ?? StockfishSingleton(),
       _injectedServerReader = serverReader,
       super(
         terminalBoardEvalStateForFen(fen) ?? const BoardEvalState.evaluating(),
       ) {
    ref.onCancel(() {
      _listening = false;
      _generation++;
      _cancelPendingSearchUpdate();
      unawaited(_stockfish.cancelEvaluationsForOwner(_ownerId));
      // Do not revive a completed A snapshot during the auto-dispose grace
      // frame in A -> B -> A. The next listener creates a fresh request owner;
      // only the panel-local display cache survives navigation.
      ref.invalidateSelf();
    });
    // Hidden or minimized, not unfocused: an endless search keeps running
    // while the user looks at another app, but not while nobody can see it.
    _windowVisible = ref.read(liveGameStreamingLifecycleProvider);
    ref.listen<bool>(
      liveGameStreamingLifecycleProvider,
      (_, visible) => _onWindowVisibilityChanged(visible),
    );
    // _start mutates the shared depth tracker; keep provider creation side-effect free.
    _startTimer = Timer(Duration.zero, () {
      _startTimer = null;
      if (!mounted) return;
      unawaited(_start());
    });
  }

  final Ref ref;
  final String fen;
  final BoardEvalConfig config;
  final StockfishSingleton _stockfish;
  static const Duration _minUiUpdateInterval = Duration(milliseconds: 80);
  Timer? _startTimer;
  bool _listening = true;
  int _generation = 0;
  late String _ownerId = StockfishSingleton.generateOwnerId(
    'boardEval',
    identityHashCode(this),
  );
  Timer? _uiUpdateTimer;
  DateTime? _lastUiUpdateAt;
  List<BoardPv>? _pendingPvs;
  int? _pendingDepth;
  int _pendingKnodes = 0;
  bool _pendingIsEvaluating = true;
  bool _pendingHasDepthProgress = false;
  bool _windowVisible = true;
  bool _searchInFlight = false;
  // An infinite search stopped for a hidden window owes one restart.
  bool _pausedWhileHidden = false;
  // A resumed search re-climbs from depth 1; shallower batches are not shown.
  int _resumeDepthFloor = 0;
  final ServerEvalReader? _injectedServerReader;
  // The best non-local reading for this position (continuity seed or server
  // row), deepest wins. While the local engine is at or below this depth it
  // may only add missing lines; past it, the local search owns the board.
  List<BoardPv> _floorPvs = const <BoardPv>[];
  int _floorDepth = 0;
  int _desiredLines = 1;

  bool get _infiniteSearch =>
      config.toEngineSettings().searchDurationFor(
        EngineComponent.principalVariation,
      ) ==
      null;

  void _onWindowVisibilityChanged(bool visible) {
    if (_windowVisible == visible) return;
    _windowVisible = visible;
    if (!mounted || !_listening) return;
    if (!visible) {
      if (_searchInFlight && _infiniteSearch) _pauseWhileHidden();
    } else if (_pausedWhileHidden) {
      _pausedWhileHidden = false;
      unawaited(_start());
    }
  }

  void _pauseWhileHidden() {
    // Keep the freshest complete reading, then free the engine (and the
    // low-priority report queue behind it) until the window is back.
    _flushPendingSearchUpdate();
    _cancelPendingSearchUpdate();
    _generation++;
    _searchInFlight = false;
    _pausedWhileHidden = true;
    _resumeDepthFloor = state.depth;
    unawaited(_stockfish.cancelEvaluationsForOwner(_ownerId));
    state = state.copyWith(isEvaluating: false);
  }

  Future<void> _start() async {
    if (!mounted || !_listening) return;
    final generation = ++_generation;
    _ownerId = StockfishSingleton.generateOwnerId(
      "boardEval",
      identityHashCode(this),
    );
    bool current() => mounted && _listening && generation == _generation;
    if (fen.isEmpty || !config.enabled) {
      _clearDepth();
      state = const BoardEvalState(
        pvs: <BoardPv>[],
        isEvaluating: false,
        depth: 0,
      );
      return;
    }
    final terminalState = terminalBoardEvalStateForFen(fen);
    if (terminalState != null) {
      _clearDepth();
      state = terminalState;
      return;
    }
    final settings = config.toEngineSettings();
    // The UCI boundary caps this to the actual legal root-move count.
    final multiPV = settings.multiPvForStockfish();
    final searchDuration = settings.searchDurationFor(
      EngineComponent.principalVariation,
    );
    final maxDepth = settings.maxDepthFor(EngineComponent.principalVariation);
    if (searchDuration == null && !_windowVisible) {
      _pausedWhileHidden = true;
      if (state.isEvaluating) state = state.copyWith(isEvaluating: false);
      return;
    }
    _desiredLines = multiPV;
    _floorPvs = const <BoardPv>[];
    _floorDepth = 0;
    _clearDepth();
    _seedFromLastReading();
    if (!state.isEvaluating) state = state.copyWith(isEvaluating: true);

    // Server first (contract rule 1): one read, then bounded retries in the
    // background while this position stays current. A sufficient server row
    // stands on its own — no local search starts at all.
    final reader = _resolveServerReader();
    if (reader != null) {
      CloudEval? serverEval;
      try {
        serverEval = await reader.fetch(fen);
      } catch (_) {
        serverEval = null;
      }
      if (!current()) return;
      if (serverEval != null) {
        _adoptServerEval(serverEval);
        if (serverEvalIsSufficient(serverEval, desiredLines: multiPV)) {
          if (state.isEvaluating) {
            state = state.copyWith(isEvaluating: false);
          }
          _recordLastBoardReading(fen, state);
          return;
        }
      }
      if (!current()) return;
      unawaited(_retryServer(reader, current));
    }

    _searchInFlight = true;
    try {
      final result = await _stockfish.evaluatePosition(
        fen,
        depth: maxDepth,
        maxDepth: searchDuration == null ? null : maxDepth,
        multiPV: multiPV,
        searchDuration: searchDuration,
        infiniteSearch: searchDuration == null,
        isCurrentPosition: true,
        allowCache: false,
        ownerId: _ownerId,
        completePvBatches: true,
        isRequestCurrent: current,
        onDepthUpdate: (depth, knodes) {
          if (current()) _onDepthUpdate(depth, knodes);
        },
        onPvUpdate: (pvs, depth) {
          if (current()) _onPvUpdate(pvs, depth);
        },
      );
      if (!current()) return;
      if (result.isCancelled ||
          result.fen != fen ||
          result.pvs.every((pv) => pv.moves.isEmpty)) {
        _cancelPendingSearchUpdate();
        state = const BoardEvalState(pvs: [], isEvaluating: false, depth: 0);
        return;
      }
      _flushPendingSearchUpdate();
      var resultPvs = _toBoardPvs(result.pvs, alreadyWhite: true);
      var resultDepth = result.depth;
      if (_floorDepth > 0 && result.depth <= _floorDepth) {
        // Deepest wins: the seed/server reading stands; the local search
        // only contributed lines the floor did not have.
        resultPvs = _mergeLocalIntoFloor(resultPvs);
        resultDepth = _floorDepth;
      } else if (result.depth > _floorDepth) {
        _floorDepth = 0;
        _floorPvs = const <BoardPv>[];
      }
      final nextDepth = monotonicSearchDepth(
        current: state.depth,
        incoming: resultDepth,
      );
      _publishDepth(nextDepth, result.knodes);
      // Final result PVs are already white-perspective per the singleton.
      state = state.applySearchUpdate(
        pvs: resultPvs,
        isEvaluating: false,
        depth: resultDepth,
        preserveExistingPvsOnDepthRegression: true,
      );
      _recordLastBoardReading(fen, state);
    } catch (_) {
      if (!current()) return;
      _cancelPendingSearchUpdate();
      state = const BoardEvalState(pvs: [], isEvaluating: false, depth: 0);
    } finally {
      if (generation == _generation) _searchInFlight = false;
    }
  }

  void _onDepthUpdate(int depth, int knodes) {
    if (!mounted) return;
    // Progress is diagnostic only: do not pair a new depth with old PVs.
    _pendingKnodes = knodes;
  }

  void _onPvUpdate(List<Pv> snapshot, int depth) {
    if (!mounted) return;
    if (depth < _resumeDepthFloor) return;
    _resumeDepthFloor = 0;
    final localPvs = _toBoardPvs(snapshot, alreadyWhite: false);
    if (_floorDepth > 0 && depth <= _floorDepth) {
      // At or below the seed/server depth nothing new is shown; the local
      // batch can still supply lines the floor lacks.
      _scheduleSearchUpdate(
        pvs: _mergeLocalIntoFloor(localPvs),
        depth: _floorDepth,
        knodes: 0,
        isEvaluating: true,
        publishDepth: true,
      );
      return;
    }
    if (depth > _floorDepth) {
      _floorDepth = 0;
      _floorPvs = const <BoardPv>[];
    }
    _scheduleSearchUpdate(
      pvs: localPvs,
      depth: depth,
      knodes: 0,
      isEvaluating: true,
      publishDepth: true,
    );
  }

  ServerEvalReader? _resolveServerReader() {
    if (_injectedServerReader != null) return _injectedServerReader;
    try {
      return ref.read(serverEvalReaderProvider);
    } catch (_) {
      return null;
    }
  }

  void _seedFromLastReading() {
    final last = _lastBoardReading;
    if (last == null || last.fen == fen) return;
    final seed = seededChildBoardEval(
      parentFen: last.fen,
      parent: last.state,
      childFen: fen,
    );
    if (seed == null) return;
    _adoptFloor(seed.pvs, seed.depth);
    state = seed;
    _publishDepth(seed.depth, 0);
    _recordLastBoardReading(fen, state);
  }

  void _adoptFloor(List<BoardPv> pvs, int depth) {
    if (depth > _floorDepth ||
        (depth == _floorDepth && pvs.length > _floorPvs.length)) {
      _floorPvs = List<BoardPv>.unmodifiable(pvs.take(_desiredLines));
      _floorDepth = depth;
    }
  }

  List<BoardPv> _mergeLocalIntoFloor(List<BoardPv> localPvs) {
    return mergeBoardPvs(
      primary: _floorPvs,
      extras: localPvs,
      desiredLines: _desiredLines,
    );
  }

  /// A server row, already White's point of view. It becomes the floor and,
  /// while it is deeper than what is on screen, the reading itself.
  void _adoptServerEval(CloudEval eval) {
    if (!mounted) return;
    final pvs = _toBoardPvs(eval.pvs, alreadyWhite: true);
    if (pvs.isEmpty) return;
    _adoptFloor(pvs, eval.depth);
    if (eval.depth > state.depth ||
        (eval.depth == state.depth && _floorPvs.length > state.pvs.length)) {
      final merged = mergeBoardPvs(
        primary: _floorPvs,
        extras: state.pvs,
        desiredLines: _desiredLines,
      );
      state = BoardEvalState(
        pvs: merged,
        isEvaluating: state.isEvaluating,
        depth: eval.depth,
      );
      _publishDepth(eval.depth, eval.knodes);
      _recordLastBoardReading(fen, state);
    }
  }

  /// Retries after the immediate read missed or was too shallow, on the
  /// shared 1/2/4/8s schedule, stopping as soon as a sufficient row lands
  /// or this position stops being current.
  Future<void> _retryServer(
    ServerEvalReader reader,
    bool Function() current,
  ) async {
    for (final delay in liveEvalRetryDelays) {
      await Future.delayed(delay);
      if (!mounted || !current()) return;
      CloudEval? eval;
      try {
        eval = await reader.fetch(fen);
      } catch (_) {
        eval = null;
      }
      if (!mounted || !current()) return;
      if (eval == null) continue;
      _adoptServerEval(eval);
      if (serverEvalIsSufficient(eval, desiredLines: _desiredLines)) return;
    }
  }

  void _scheduleSearchUpdate({
    List<BoardPv>? pvs,
    required int depth,
    required int knodes,
    required bool isEvaluating,
    required bool publishDepth,
  }) {
    if (!mounted) return;
    if (pvs != null) _pendingPvs = pvs;
    _pendingDepth =
        _pendingDepth == null
            ? depth
            : monotonicSearchDepth(current: _pendingDepth!, incoming: depth);
    if (knodes > 0) _pendingKnodes = knodes;
    _pendingIsEvaluating = isEvaluating;
    _pendingHasDepthProgress = _pendingHasDepthProgress || publishDepth;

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

  void _flushPendingSearchUpdate({DateTime? now}) {
    if (!mounted || !_listening || _pendingDepth == null) return;
    _uiUpdateTimer?.cancel();
    _uiUpdateTimer = null;
    final pvs = _pendingPvs;
    final depth = _pendingDepth!;
    final knodes = _pendingKnodes;
    final isEvaluating = _pendingIsEvaluating;
    final hasDepthProgress = _pendingHasDepthProgress;
    _pendingPvs = null;
    _pendingDepth = null;
    _pendingKnodes = 0;
    _pendingIsEvaluating = true;
    _pendingHasDepthProgress = false;
    _lastUiUpdateAt = now ?? DateTime.now();

    final nextDepth = monotonicSearchDepth(
      current: state.depth,
      incoming: depth,
    );
    final nextState = state.applySearchUpdate(
      pvs: pvs,
      isEvaluating: isEvaluating,
      depth: nextDepth,
      preserveExistingPvsOnDepthRegression: true,
    );

    if (nextState.depth == state.depth &&
        nextState.isEvaluating == state.isEvaluating &&
        _boardPvsEqual(nextState.pvs, state.pvs)) {
      return;
    }

    if (hasDepthProgress) {
      _publishDepth(nextDepth, knodes);
    }
    state = nextState;
    _recordLastBoardReading(fen, state);
  }

  void _cancelPendingSearchUpdate() {
    _uiUpdateTimer?.cancel();
    _uiUpdateTimer = null;
    _pendingPvs = null;
    _pendingDepth = null;
    _pendingKnodes = 0;
    _pendingIsEvaluating = true;
    _pendingHasDepthProgress = false;
  }

  void _publishDepth(int depth, int knodes) {
    ref
        .read(engineDepthTrackerProvider.notifier)
        .update(
          component: EngineComponent.principalVariation,
          progress: EngineSearchProgress(
            depth: depth,
            kiloNodes: knodes,
            fenFragment: fen,
          ),
          context: 'desktop board D:$depth',
          allowDecrease: false,
        );
  }

  void _clearDepth() {
    ref
        .read(engineDepthTrackerProvider.notifier)
        .clear(EngineComponent.principalVariation, reason: 'desktop board');
  }

  List<BoardPv> _toBoardPvs(List<Pv> pvs, {required bool alreadyWhite}) {
    final out = <BoardPv>[];
    for (final pv in pvs) {
      if (pv.moves.isEmpty) continue;
      final normalized =
          alreadyWhite
              ? (cp: pv.cp, isMate: pv.isMate, mate: pv.mate)
              : _normalizeToWhite(pv, fen);
      out.add(
        BoardPv(
          evaluation: _toPawns(normalized.cp),
          mate: normalized.isMate ? normalized.mate : null,
          moves: pv.moves,
        ),
      );
    }
    return List<BoardPv>.unmodifiable(out);
  }

  @override
  void dispose() {
    _startTimer?.cancel();
    _startTimer = null;
    _cancelPendingSearchUpdate();
    // Tear down the in-flight Stockfish job tied to this widget so the engine
    // can move on to the next position immediately rather than burning cycles.
    unawaited(_stockfish.cancelEvaluationsForOwner(_ownerId));
    super.dispose();
  }
}

String threatFenForBoardEval(String fen) {
  final parts = fen.split(' ');
  if (parts.length < 4) return fen;

  final turn = parts[1];
  if (turn != 'w' && turn != 'b') return fen;
  parts[1] = turn == 'w' ? 'b' : 'w';
  parts[3] = '-';
  return parts.join(' ');
}

bool _boardPvsEqual(List<BoardPv> a, List<BoardPv> b) {
  if (identical(a, b)) return true;
  if (a.length != b.length) return false;
  for (var i = 0; i < a.length; i++) {
    if (a[i] != b[i]) return false;
  }
  return true;
}

double _toPawns(int cp) {
  // Mate scores are encoded as ±100000 in centipawns by the singleton; pin the
  // bar to ±10 pawns so the visual fills the meter without being absurd.
  if (cp.abs() >= 100000) {
    return cp.isNegative ? -10.0 : 10.0;
  }
  return cp / 100.0;
}

({int cp, bool isMate, int? mate}) _normalizeToWhite(Pv pv, String fen) {
  if (pv.whitePerspective) {
    return (cp: pv.cp, isMate: pv.isMate, mate: pv.mate);
  }
  final parts = fen.split(' ');
  final isWhite = parts.length > 1 ? parts[1] == 'w' : true;
  final sign = isWhite ? 1 : -1;
  return (
    cp: pv.cp * sign,
    isMate: pv.isMate,
    mate: pv.mate == null ? null : pv.mate! * sign,
  );
}

final _boardEvalConfigProvider = Provider<BoardEvalConfig>((ref) {
  final snapshot = ref.watch(engineSettingsProviderNew);
  final settings = snapshot.valueOrNull ?? const EngineSettings();
  final preferences = ref.watch(boardAnalysisPreferencesProvider);
  // A Play game's help is chosen apart from the Board's analysis.
  final playDemand = ref.watch(playStockfishDemandProvider);
  return BoardEvalConfig(
    enabled:
        snapshot.hasValue &&
        (playDemand ||
            (!preferences.paused &&
                (preferences.stockfishAnalysis ||
                    preferences.stockfishBar(settings)))),
    searchTimeIndex: settings.searchTimeIndex,
    principalVariationIndex: preferences.stockfishLineIndex,
  );
});

final boardEvalProvider = StateNotifierProvider.autoDispose
    .family<BoardEvalNotifier, BoardEvalState, String>((ref, fen) {
      // An absent position is idle regardless of late settings restoration.
      final config =
          fen.isEmpty
              ? const BoardEvalConfig(
                enabled: false,
                searchTimeIndex: 0,
                principalVariationIndex: 0,
              )
              : ref.watch(_boardEvalConfigProvider);
      return BoardEvalNotifier(ref, fen, config);
    });

@immutable
class BoardEvalConfig {
  const BoardEvalConfig({
    required this.enabled,
    required this.searchTimeIndex,
    required this.principalVariationIndex,
  });

  final bool enabled;
  final int searchTimeIndex;
  final int principalVariationIndex;

  EngineSettings toEngineSettings() {
    return EngineSettings(
      showEngineAnalysis: enabled,
      searchTimeIndex: searchTimeIndex,
      principalVariationIndex: principalVariationIndex,
    );
  }

  @override
  bool operator ==(Object other) {
    return identical(this, other) ||
        other is BoardEvalConfig &&
            other.enabled == enabled &&
            other.searchTimeIndex == searchTimeIndex &&
            other.principalVariationIndex == principalVariationIndex;
  }

  @override
  int get hashCode =>
      Object.hash(enabled, searchTimeIndex, principalVariationIndex);
}
