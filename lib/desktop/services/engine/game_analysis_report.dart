import 'dart:async';
import 'dart:math' as math;

import 'package:dartchess/dartchess.dart';
import 'package:flutter/foundation.dart';

import 'package:chessever/screens/chessboard/analysis/chess_game.dart';
import 'package:chessever/screens/chessboard/provider/stockfish_singleton.dart';
import 'package:chessever/desktop/services/engine/lichess_judgment.dart';
import 'package:chessever/desktop/services/engine/move_position_facts.dart';

enum GameReportStatus { idle, running, completed, cancelled, failed }

/// The desktop app owns one Stockfish process, so visible whole-game reports
/// and the live board search cannot make progress at the same time. Hidden
/// automatic reports stay in the background; a report only borrows the engine
/// when the user is looking at its running progress UI.
bool shouldRunLiveBoardAnalysis({
  required bool isForeground,
  required bool reportVisible,
  required bool reportRunning,
}) => isForeground && !(reportVisible && reportRunning);

enum GameMoveClassification {
  brilliant('Brilliant'),
  goodMove('Great'),
  bestMove('Top move'),
  missedWin('Missed Win'),
  inaccuracy('Inaccuracy'),
  mistake('Mistake'),
  blunder('Blunder'),
  bookMove('Book');

  const GameMoveClassification(this.label);
  final String label;

  /// Labels that mean the move did measurable damage. Book never displaces
  /// these — a line being popular is no defence.
  bool get isNegative =>
      this == GameMoveClassification.inaccuracy ||
      this == GameMoveClassification.mistake ||
      this == GameMoveClassification.blunder ||
      this == GameMoveClassification.missedWin;
}

/// Evaluation policy is selected only after the caller establishes provenance.
/// It never grants verified-source trust or changes source evaluations.
enum GameReportEvidencePolicy { native, verifiedSource }

@immutable
class GameReportLine {
  const GameReportLine({
    required this.moves,
    required this.depth,
    this.centipawns,
    this.mate,
  });

  final List<String> moves;
  final int depth;
  final int? centipawns;
  final int? mate;
}

/// Identity of one genuine native-engine snapshot, not official-source trust.
/// All lines must be from the same completed effective-depth MultiPV batch.
@immutable
class GameReportSearchEvidence {
  const GameReportSearchEvidence({
    required this.engineId,
    required this.searchId,
    required this.complete,
  });
  final String engineId;
  final String searchId;
  final bool complete;
}

@immutable
class GameReportPosition {
  const GameReportPosition({
    required this.fen,
    required this.lines,
    this.search,
    this.uncertainty,
  });

  final String fen;
  final List<GameReportLine> lines;
  final GameReportSearchEvidence? search;

  /// A bounded confirmation failed. Keep measured evaluations, withhold praise.
  final String? uncertainty;

  GameReportLine get bestLine => lines.first;
}

@immutable
class GameReportConfirmationBudget {
  const GameReportConfirmationBudget({
    this.maxConflicts = 6,
    this.maxSearchesPerConflict = 6,
    this.depths = const [18, 20],
    this.maxNodesPerSearch = 6000000,
    this.maxTimePerSearch = const Duration(seconds: 12),
    this.maxTimePerConflict = const Duration(seconds: 36),
    this.maxTimeTotal = const Duration(seconds: 90),
  });
  final int maxConflicts;
  final int maxSearchesPerConflict;
  final List<int> depths;
  final int maxNodesPerSearch;
  final Duration maxTimePerSearch;
  final Duration maxTimePerConflict;
  final Duration maxTimeTotal;
}

@immutable
class GameReportConfirmationRequest {
  const GameReportConfirmationRequest({
    required this.fen,
    required this.depth,
    required this.multiPv,
    required this.maxNodes,
    required this.maxTime,
  });
  final String fen;
  final int depth;
  final int multiPv;
  final int maxNodes;
  final Duration maxTime;
}

typedef GameReportConfirmationEvaluator =
    Future<GameReportPosition> Function(GameReportConfirmationRequest request);

@immutable
class GameReportRootComparison {
  const GameReportRootComparison({
    required this.played,
    required this.alternative,
    required this.playedLossPp,
    required this.alternativeGapPp,
  });
  final GameReportLine played;
  final GameReportLine alternative;
  final double playedLossPp;
  final double alternativeGapPp;
}

@immutable
class GameReportMove {
  const GameReportMove({
    required this.ply,
    required this.san,
    required this.uci,
    required this.isWhite,
    required this.classification,
    required this.evaluation,
    this.bestAlternative,
  });

  final int ply;
  final String san;
  final String uci;
  final bool isWhite;

  /// Null when the move is neutral and does not warrant a named category.
  final GameMoveClassification? classification;
  final GameReportLine evaluation;
  final String? bestAlternative;
}

@immutable
class GameAnalysisReport {
  const GameAnalysisReport({
    required this.fingerprint,
    required this.positions,
    required this.moves,
    required this.whiteAccuracy,
    required this.blackAccuracy,
    required this.generatedAt,
    this.whiteEstimatedRating,
    this.blackEstimatedRating,
  });

  final String fingerprint;
  final List<GameReportPosition> positions;
  final List<GameReportMove> moves;
  final double whiteAccuracy;
  final double blackAccuracy;
  final int? whiteEstimatedRating;
  final int? blackEstimatedRating;
  final DateTime generatedAt;

  int count(GameMoveClassification classification, {required bool white}) =>
      moves
          .where(
            (move) =>
                move.isWhite == white && move.classification == classification,
          )
          .length;
}

@immutable
class GameReportState {
  const GameReportState({
    this.status = GameReportStatus.idle,
    this.progress = 0,
    this.completedPositions = 0,
    this.totalPositions = 0,
    this.report,
    this.message,
  });

  final GameReportStatus status;
  final double progress;
  final int completedPositions;
  final int totalPositions;
  final GameAnalysisReport? report;
  final String? message;

  bool get isRunning => status == GameReportStatus.running;
}

typedef GameReportEvaluator =
    Future<EnhancedCloudEval> Function(
      String fen, {
      required int depth,
      required int multiPv,
      required String ownerId,
      void Function(int reachedDepth, int knodes)? onProgress,
    });

/// How many database games reached [fen] and then played [uci], having arrived
/// through [path].
///
/// Identical to mobile's typedef of the same name: book detection has to agree
/// across the apps, so both drive it through the same shape and the same
/// gamebase query.
typedef GameReportBookLookup =
    Future<int?> Function(String fen, String uci, List<String> path);

/// Produces a whole report off-device.
///
/// The server runs a checksummed copy of the algorithm below on the same
/// engine, so what comes back is what the three passes would have produced —
/// which is the only reason it is allowed to stand in for them.
///
/// [onProgress] drives the same progress UI the engine passes drive.
/// [isCancelled] is polled so leaving the tab stops the wait.
typedef GameReportRemoteRunner =
    Future<GameAnalysisReport> Function(
      ChessGame game, {
      int? whiteRating,
      int? blackRating,
      required void Function(double progress, String message) onProgress,
      required bool Function() isCancelled,
    });

/// Owns one board tab's session-only whole-game analysis.
class GameAnalysisReportController extends ChangeNotifier {
  GameAnalysisReportController({
    StockfishSingleton? stockfish,
    GameReportEvaluator? evaluator,
    GameReportBookLookup? bookLookup,
    GameReportRemoteRunner? remoteRunner,
  }) : _stockfish = stockfish ?? StockfishSingleton(),
       _evaluator = evaluator,
       _bookLookup = bookLookup,
       _remoteRunner = remoteRunner;

  /// Principal search depth. Slightly above mobile (12) — desktops are faster
  /// per node, but full MultiPV-3-at-18 on every ply was slower than mobile's
  /// multipass design. Depth alone is not the win; **when** we spend MultiPV is.
  static const int reportDepth = 14;
  static const int reportMultiPv = 3;

  /// High-precision !! verification only (same depth family as mobile 16).
  static const int brilliantDepth = 16;
  static const int brilliantMultiPv = 3;

  /// Node count (in thousands) at which one position's search is treated as
  /// ~63% complete. Stockfish reports cumulative `nodes` on nearly every info
  /// line, so a node-driven fraction advances the bar on every engine tick —
  /// far smoother than the discrete depth steps, which leave the bar flat
  /// through the long final-depth tail. The exact value only shapes the curve;
  /// the per-position completion always snaps to the full slice regardless.
  static const double reportKnodeReference = 500;

  /// How often the bar is redrawn while a server report is in flight. Shorter
  /// than the progress widget's 220ms ease on purpose: a tick that lands before
  /// the previous one has finished easing reads as one continuous slide, where
  /// a slower tick reads as step-pause-step. Only the bar's own subtree
  /// rebuilds, so five frames a second costs nothing.
  static const Duration remoteProgressTick = Duration(milliseconds: 200);

  /// How quickly the creep spends its allowance. One time constant in, it has
  /// covered ~63% of what it is allowed to cover, and it keeps slowing after —
  /// so a long silence still moves the bar, just less and less.
  static const Duration remoteProgressTimeConstant = Duration(seconds: 45);

  /// The fraction of the remaining distance the creep may cover on its own.
  /// Deliberately under half: this is a sign of life, not a claim about how
  /// much of the report is done.
  static const double remoteProgressCreepShare = 0.35;

  /// The creep's asymptote. Only a real server fraction may take the bar above
  /// this, and only the finished report takes it to 1.
  static const double remoteProgressCeiling = 0.97;

  /// Listeners hear running progress at most this often. Stockfish reports
  /// nodes on nearly every info line, far faster than a bar can show, and the
  /// progress widget eases over 220ms anyway. [state] is always current; the
  /// start, the end, a cancel or a failure is heard at once.
  static const Duration progressNotifyInterval = Duration(milliseconds: 100);

  final StockfishSingleton _stockfish;
  final GameReportEvaluator? _evaluator;
  final GameReportBookLookup? _bookLookup;
  final GameReportRemoteRunner? _remoteRunner;
  late final String _ownerId = StockfishSingleton.generateOwnerId(
    'gameReport',
    identityHashCode(this),
  );
  GameReportState _state = const GameReportState();
  int _generation = 0;
  bool _disposed = false;
  Timer? _remoteProgressTimer;
  final Stopwatch _remoteProgressSilence = Stopwatch();
  double _remoteProgressAnchor = 0;
  String _remoteProgressMessage = '';
  Timer? _progressNotifyCooldown;
  bool _progressNotifyPending = false;

  GameReportState get state => _state;

  void invalidate() {
    _generation++;
    _stopRemoteProgress();
    if (_state.isRunning) {
      unawaited(_stockfish.cancelEvaluationsForOwner(_ownerId));
    }
    _setState(const GameReportState());
  }

  /// Shows [report] as this tab's completed report without running anything.
  ///
  /// Used to restore a session or cached report, which must never spend a
  /// second allowance. Returns false while a run is in flight.
  bool adoptCompletedReport(GameAnalysisReport report) {
    if (_disposed || _state.isRunning) return false;
    _generation++;
    _stopRemoteProgress();
    _setState(
      GameReportState(
        status: GameReportStatus.completed,
        progress: 1,
        completedPositions: report.positions.length,
        totalPositions: report.positions.length,
        report: report,
      ),
    );
    return true;
  }

  /// Stops the running report. The lifetime allowance is recorded only after
  /// a successful delivery; a cancelled run consumes no new allowance.
  Future<void> cancel() async {
    if (!_state.isRunning) return;
    _generation++;
    _stopRemoteProgress();
    await _stockfish.cancelEvaluationsForOwner(_ownerId);
    _setState(
      const GameReportState(
        status: GameReportStatus.cancelled,
        message: 'Analysis cancelled. No partial report was saved.',
      ),
    );
  }

  Future<void> analyze(
    ChessGame game, {
    int? whiteRating,
    int? blackRating,
  }) async {
    if (_state.isRunning || game.mainline.isEmpty) return;

    // The server runs this same algorithm on the same engine, so when it is
    // reachable it produces this report without spending the user's CPU on it.
    // A refusal that is about the caller rather than the game (not signed in,
    // over quota, offline) falls through to the passes below — the review still
    // works, it just costs battery.
    final remote = _remoteRunner;
    if (remote != null &&
        await _analyzeRemotely(
          remote,
          game,
          whiteRating: whiteRating,
          blackRating: blackRating,
        )) {
      return;
    }

    final generation = ++_generation;
    final fingerprint = gameReportFingerprint(game);
    final fens = gameReportFens(game);
    final totalMoves = game.mainline.length;
    // Primary (one line each FEN) + refinement (one unit per mainline move,
    // whether or not MultiPV actually runs). Brilliant is a small tail on top.
    final primaryAndRefineUnits = fens.length + totalMoves;
    _setState(
      GameReportState(
        status: GameReportStatus.running,
        totalPositions: primaryAndRefineUnits,
        message: 'Preparing Stockfish…',
      ),
    );

    // Network-bound and independent of the engine, so it runs alongside the
    // Stockfish passes and is collected just before the report is assembled —
    // the opening lookups cost no extra wall-clock. [_probeBookMoves] swallows
    // its own failures, so this future never needs a catch of its own.
    final bookGameCountsFuture = _probeBookMoves(
      game,
      fens,
      generation: generation,
    );

    final positions = <GameReportPosition>[];
    final evaluatedPositions = <String, GameReportPosition>{};
    try {
      // Pass 1: single PV for every position. Graph, accuracy, and loss labels
      // only need PV1. MultiPV-3-everywhere was the main desktop slowdown vs
      // mobile (mobile does MultiPV 1 first, then MultiPV only where praise
      // labels need an alternative).
      for (var i = 0; i < fens.length; i++) {
        if (_disposed || generation != _generation) return;
        final fen = fens[i];
        final terminal = terminalGameReportPosition(fen);
        late final GameReportPosition position;
        if (terminal != null) {
          position = terminal;
        } else {
          final reused = evaluatedPositions[fen];
          if (reused != null) {
            position = reused;
          } else {
            position = await _evaluateWithPreemptRetry(
              fen,
              generation: generation,
              depth: reportDepth,
              multiPv: 1,
              completedPositions: i,
              totalPositions: primaryAndRefineUnits,
              progress: (i + 0.5) / primaryAndRefineUnits,
              message: 'Analyzing position ${i + 1} of ${fens.length}',
            );
            evaluatedPositions[fen] = position;
          }
        }
        if (_disposed || generation != _generation) return;
        positions.add(position);
        final done = i + 1;
        _reportProgress(
          generation: generation,
          progress: done / primaryAndRefineUnits,
          completedPositions: done,
          totalPositions: primaryAndRefineUnits,
          message: 'Analyzing position $done of ${fens.length}',
        );
      }

      // Pass 2: MultiPV only where Best / Great / Brilliant need an alternative
      // line. Bad moves keep their cheap PV1 eval.
      final winPercentages = positions
          .map((position) => gameReportWinPercentage(position.bestLine))
          .toList(growable: false);
      final refinedPositions = <String, GameReportPosition>{};
      for (var moveIndex = 0; moveIndex < totalMoves; moveIndex++) {
        if (_disposed || generation != _generation) return;
        final completedBefore = fens.length + moveIndex;
        final needsRefinement = gameReportMoveNeedsMultiPv(
          index: moveIndex,
          game: game,
          positions: positions,
          winPercentages: winPercentages,
        );
        if (needsRefinement) {
          final fen = fens[moveIndex];
          final reused = refinedPositions[fen];
          late final GameReportPosition refined;
          if (reused != null) {
            refined = reused;
          } else {
            refined = await _evaluateWithPreemptRetry(
              fen,
              generation: generation,
              depth: reportDepth,
              multiPv: reportMultiPv,
              completedPositions: completedBefore,
              totalPositions: primaryAndRefineUnits,
              progress: (completedBefore + 0.5) / primaryAndRefineUnits,
              message: 'Refining move ${moveIndex + 1} of $totalMoves',
            );
            refinedPositions[fen] = refined;
          }
          positions[moveIndex] = refined;
        }
        final done = completedBefore + 1;
        _reportProgress(
          generation: generation,
          progress: done / primaryAndRefineUnits,
          completedPositions: done,
          totalPositions: primaryAndRefineUnits,
          message: 'Refining move ${moveIndex + 1} of $totalMoves',
        );
      }

      // Pass 3: deeper !! verify only for candidates (usually few or none).
      final refinedWinPct = positions
          .map((position) => gameReportWinPercentage(position.bestLine))
          .toList(growable: false);
      final brilliantCandidates = <int>[];
      for (var moveIndex = 0; moveIndex < totalMoves; moveIndex++) {
        if (isBrilliantCandidate(
          index: moveIndex,
          game: game,
          positions: positions,
          winPercentages: refinedWinPct,
        )) {
          brilliantCandidates.add(moveIndex);
        }
      }
      for (var c = 0; c < brilliantCandidates.length; c++) {
        if (_disposed || generation != _generation) return;
        final moveIndex = brilliantCandidates[c];
        final fen = fens[moveIndex];
        final deep = await _evaluateWithPreemptRetry(
          fen,
          generation: generation,
          depth: brilliantDepth,
          multiPv: brilliantMultiPv,
          completedPositions: primaryAndRefineUnits,
          totalPositions: primaryAndRefineUnits,
          progress:
              0.92 + 0.08 * (c + 0.5) / math.max(1, brilliantCandidates.length),
          message:
              'Verifying brilliant candidate ${c + 1} of ${brilliantCandidates.length}',
        );
        if (_disposed || generation != _generation) return;
        positions[moveIndex] = deep;
        // Keep MultiPV on the after-position so the next move's alternatives
        // are not clobbered by a multiPv:1 overwrite.
        final afterFen = fens[moveIndex + 1];
        if (terminalGameReportPosition(afterFen) == null) {
          final deepAfter = await _evaluateWithPreemptRetry(
            afterFen,
            generation: generation,
            depth: brilliantDepth,
            multiPv: brilliantMultiPv,
            completedPositions: primaryAndRefineUnits,
            totalPositions: primaryAndRefineUnits,
            progress:
                0.92 + 0.08 * (c + 1) / math.max(1, brilliantCandidates.length),
            message:
                'Verifying brilliant candidate ${c + 1} of ${brilliantCandidates.length}',
          );
          if (_disposed || generation != _generation) return;
          positions[moveIndex + 1] = deepAfter;
        }
      }

      // The frozen pass-2 win-percentage selection above deliberately stays
      // frozen. Reconcile only suspect final snapshots, then rebuild ALL graph,
      // accuracy, ratings and labels from the same reconciled position list.
      final confirmedPositions = await confirmGameReportConsistency(
        game: game,
        positions: positions,
        isCancelled: () => _disposed || generation != _generation,
        cancelSearch: () => _stockfish.cancelEvaluationsForOwner(_ownerId),
        evaluate:
            (request) => _evaluate(
              request.fen,
              depth: request.depth,
              multiPv: request.multiPv,
              ownerId: _ownerId,
              maxTime: request.maxTime,
              maxNodes: request.maxNodes,
            ),
      );
      if (_disposed || generation != _generation) return;
      final report = buildGameAnalysisReport(
        game: game,
        fingerprint: fingerprint,
        positions: confirmedPositions,
        whiteRating: whiteRating,
        blackRating: blackRating,
        bookGameCounts: await bookGameCountsFuture,
      );
      if (_disposed || generation != _generation) return;
      _setState(
        GameReportState(
          status: GameReportStatus.completed,
          progress: 1,
          completedPositions: primaryAndRefineUnits,
          totalPositions: primaryAndRefineUnits,
          report: report,
          message:
              confirmedPositions.any((p) => p.uncertainty != null)
                  ? 'Some engine evidence is unresolved. Unsupported praise was withheld.'
                  : null,
        ),
      );
    } on StockfishUnavailableException catch (error) {
      if (generation != _generation) return;
      _fail('Stockfish is unavailable: $error');
    } catch (error) {
      if (generation != _generation) return;
      _fail('Game analysis failed: $error');
    }
  }

  /// Runs the report on the server, driving the same state machine the engine
  /// passes drive.
  ///
  /// Returns true when the outcome is final — the report arrived, the user
  /// cancelled, or the game itself was rejected. Returns false when the failure
  /// was about reaching the service rather than about this game, which is the
  /// signal to analyse locally instead.
  Future<bool> _analyzeRemotely(
    GameReportRemoteRunner remote,
    ChessGame game, {
    int? whiteRating,
    int? blackRating,
  }) async {
    final generation = ++_generation;
    final fingerprint = gameReportFingerprint(game);
    // The server reports one fraction for the whole job rather than a position
    // count, so the progress UI is driven by that fraction alone. Totals are
    // set to the move count purely so the existing widgets have a scale.
    final totalUnits = game.mainline.length;
    _setState(
      GameReportState(
        status: GameReportStatus.running,
        totalPositions: totalUnits,
        message: 'Sending game for analysis…',
      ),
    );
    _startRemoteProgress(
      generation: generation,
      totalUnits: totalUnits,
      message: 'Sending game for analysis…',
    );

    try {
      final report = await remote(
        game,
        whiteRating: whiteRating,
        blackRating: blackRating,
        onProgress:
            (progress, message) => _anchorRemoteProgress(
              generation: generation,
              totalUnits: totalUnits,
              serverProgress: progress,
              message: message,
            ),
        isCancelled: () => _disposed || generation != _generation,
      );

      if (_disposed || generation != _generation) return true;
      if (report.fingerprint != fingerprint) {
        // Belt and braces: the client checks this too, and everything
        // downstream is keyed on the fingerprint.
        _fail('The server analysed a different game.');
        return true;
      }
      _setState(
        GameReportState(
          status: GameReportStatus.completed,
          progress: 1,
          completedPositions: totalUnits,
          totalPositions: totalUnits,
          report: report,
        ),
      );
      return true;
    } catch (error) {
      // A cancelled or superseded run has already had its state set by whoever
      // cancelled it; anything else means the server did not answer, and the
      // engine below can analyse any game the server declined to. So every
      // remaining failure falls back rather than surfacing: the user gets their
      // report, it just costs battery.
      if (_disposed || generation != _generation) return true;
      debugPrint(
        '[GameReport] server analysis unavailable ($error); analysing locally',
      );
      return false;
    } finally {
      _stopRemoteProgress();
    }
  }

  /// Keeps the progress bar moving while the server is quiet.
  ///
  /// A server report only speaks on its poll interval, and its first spoken
  /// fraction can be a minute away: the job queues, then a container cold
  /// starts, and only then does the first callback land. A determinate bar
  /// parked at 0% through that reads as a hang, and the user cancels a report
  /// that was working fine. So between server updates the bar creeps — it eases
  /// toward, but never reaches, [remoteProgressCeiling], covering at most
  /// [remoteProgressCreepShare] of the distance still to run, on a
  /// [remoteProgressTimeConstant] curve that slows the longer the silence
  /// lasts. Every real fraction re-anchors the curve, so the creep is always a
  /// floor under the truth and never races ahead of it.
  void _startRemoteProgress({
    required int generation,
    required int totalUnits,
    required String message,
  }) {
    _stopRemoteProgress();
    _remoteProgressAnchor = 0;
    _remoteProgressMessage = message;
    _remoteProgressSilence
      ..reset()
      ..start();
    _remoteProgressTimer = Timer.periodic(
      remoteProgressTick,
      (_) =>
          _emitRemoteProgress(generation: generation, totalUnits: totalUnits),
    );
  }

  void _stopRemoteProgress() {
    _remoteProgressTimer?.cancel();
    _remoteProgressTimer = null;
    _remoteProgressSilence.stop();
  }

  /// Takes a real fraction from the server and restarts the creep from it.
  ///
  /// The anchor never drops below what is already on screen: the Worker's own
  /// fraction is monotonic, but a value that lands below the creep would
  /// otherwise freeze the bar until the curve climbed back to where it already
  /// was — the exact stall this is here to prevent.
  void _anchorRemoteProgress({
    required int generation,
    required int totalUnits,
    required double serverProgress,
    required String message,
  }) {
    if (_disposed || generation != _generation) return;
    // Capped at 0.99 even for a server that says 1: a bar reaching full while
    // the report is still being fetched is its own kind of stall.
    _remoteProgressAnchor = math.max(
      serverProgress.clamp(0.0, 0.99),
      _state.progress,
    );
    _remoteProgressMessage = message;
    _remoteProgressSilence
      ..reset()
      ..start();
    _emitRemoteProgress(generation: generation, totalUnits: totalUnits);
  }

  void _emitRemoteProgress({required int generation, required int totalUnits}) {
    if (_disposed || generation != _generation) {
      _stopRemoteProgress();
      return;
    }
    final anchor = _remoteProgressAnchor;
    final headroom = remoteProgressCeiling - anchor;
    final creep =
        headroom <= 0
            ? 0.0
            : headroom *
                remoteProgressCreepShare *
                (1 -
                    math.exp(
                      -_remoteProgressSilence.elapsedMilliseconds /
                          remoteProgressTimeConstant.inMilliseconds,
                    ));
    final displayed = math.min(0.99, anchor + creep);
    _reportProgress(
      generation: generation,
      progress: displayed,
      completedPositions: (totalUnits * displayed).round(),
      totalPositions: totalUnits,
      message: _remoteProgressMessage,
    );
  }

  /// Walks the game from move one asking how many database games played each
  /// move, and keeps every answer it gets.
  ///
  /// Copied from mobile so both apps call the same moves theory. Each ply is
  /// judged on its own count — a move with [kBookMoveMinGames] or more games is
  /// theory, whatever the ply before it did. Move orders dip out of the
  /// database and transpose straight back into a main line, and the board's own
  /// opening explorer counts those transpositions, so a single quiet ply must
  /// not close the book on everything after it. The walk stops only once theory
  /// is properly gone: [kBookProbeDryStreak] plies in a row below the
  /// threshold, or the [kBookProbeMaxPlies] runaway guard.
  ///
  /// Lookups go out [kBookProbeConcurrency] at a time. The walk is collected
  /// after the Stockfish passes, which take minutes, so this is about not
  /// opening a burst of connections rather than about latency.
  ///
  /// The tree is an enhancement, never a dependency: a failed lookup leaves
  /// that ply unknown rather than failing the report.
  Future<List<int?>> _probeBookMoves(
    ChessGame game,
    List<String> fens, {
    required int generation,
  }) async {
    final counts = List<int?>.filled(game.mainline.length, null);
    final lookup = _bookLookup;
    if (lookup == null) return counts;

    // The gamebase infers a position's ply from the FEN's side-to-move and
    // fullmove number. A game set up from a custom position carries counters
    // that describe that position, not a real opening, so every lookup would be
    // answering a question about the wrong ply. Such a game has no book by
    // definition — skip the walk rather than spend requests misaddressing it.
    if (game.startingFen != kInitialFEN) return counts;

    final limit = math.min(game.mainline.length, kBookProbeMaxPlies);
    final line = game.mainline.map((move) => move.uci).toList(growable: false);
    // The engine passes normally outlast this walk, but a stalled database must
    // not be what holds a finished report open. Whatever theory was resolved
    // before the budget ran out is kept.
    final elapsed = Stopwatch()..start();
    var dryStreak = 0;

    for (var start = 0; start < limit; start += kBookProbeConcurrency) {
      if (_disposed || generation != _generation) return counts;
      if (elapsed.elapsed > kBookProbeBudget) return counts;
      final end = math.min(start + kBookProbeConcurrency, limit);
      final wave = await Future.wait<int?>([
        for (var i = start; i < end; i++)
          _bookGameCount(lookup, fens[i], line[i], line.sublist(0, i)),
      ]);
      if (_disposed || generation != _generation) return counts;
      for (var offset = 0; offset < wave.length; offset++) {
        final total = wave[offset];
        counts[start + offset] = total;
        // An unknown answer counts as dry: it is not evidence of theory, and a
        // database that has stopped answering should end the walk, not spend
        // the whole budget timing out ply after ply.
        if (total == null || total < kBookMoveMinGames) {
          dryStreak++;
        } else {
          dryStreak = 0;
        }
      }
      if (dryStreak >= kBookProbeDryStreak) return counts;
    }
    return counts;
  }

  /// One opening lookup, resolving to null on timeout or failure so a flaky
  /// database costs one unknown ply instead of the whole report.
  Future<int?> _bookGameCount(
    GameReportBookLookup lookup,
    String fen,
    String uci,
    List<String> path,
  ) async {
    try {
      return await lookup(fen, uci, path).timeout(kBookLookupTimeout);
    } catch (_) {
      return null;
    }
  }

  Future<GameReportPosition> _evaluateWithPreemptRetry(
    String fen, {
    required int generation,
    required int depth,
    required int multiPv,
    required int completedPositions,
    required int totalPositions,
    required double progress,
    required String message,
  }) async {
    while (true) {
      if (_disposed || generation != _generation) {
        throw const _ReportPositionPreempted();
      }
      try {
        return await _evaluate(
          fen,
          depth: depth,
          multiPv: multiPv,
          ownerId: _ownerId,
          onProgress: (reached, knodes) {
            if (knodes <= 0) return;
            final within = 1 - 1 / (1 + knodes / reportKnodeReference);
            _reportProgress(
              generation: generation,
              progress: (progress + 0.02 * within).clamp(0.0, 0.99),
              completedPositions: completedPositions,
              totalPositions: totalPositions,
              message: message,
            );
          },
        );
      } on _ReportPositionPreempted {
        if (_disposed || generation != _generation) {
          throw const _ReportPositionPreempted();
        }
        _reportProgress(
          generation: generation,
          progress: _state.progress,
          completedPositions: completedPositions,
          totalPositions: totalPositions,
          message: 'Waiting for live position analysis…',
        );
        await Future<void>.delayed(const Duration(milliseconds: 100));
      }
    }
  }

  int _searchSerial = 0;

  Future<GameReportPosition> _evaluate(
    String fen, {
    required int depth,
    required int multiPv,
    required String ownerId,
    Duration? maxTime,
    int? maxNodes,
    void Function(int reachedDepth, int knodes)? onProgress,
  }) async {
    final searchId = '${_ownerId}_${_searchSerial++}';
    var nodeLimitReached = false;
    void progress(int reachedDepth, int knodes) {
      if (maxNodes != null && knodes * 1000 >= maxNodes && !nodeLimitReached) {
        nodeLimitReached = true;
        unawaited(_stockfish.cancelEvaluationsForOwner(ownerId));
      }
      onProgress?.call(reachedDepth, knodes);
    }

    final customEvaluator = _evaluator;
    final result =
        customEvaluator != null
            ? await customEvaluator(
              fen,
              depth: depth,
              multiPv: multiPv,
              ownerId: ownerId,
              onProgress: progress,
            )
            : await _stockfish.evaluatePosition(
              fen,
              depth: depth,
              maxDepth: depth,
              maxNodes: maxNodes,
              searchDuration: maxTime,
              multiPV: multiPv,
              completePvBatches: true,
              // Report searches are background work. Live board analysis must
              // remain responsive and may preempt this job; the caller retries
              // the same report position when that happens.
              isCurrentPosition: false,
              // Cache entries from ordinary board searches may contain mixed
              // depths. Reuse only our own completed snapshots within a pass.
              allowCache: false,
              ownerId: ownerId,
              onDepthUpdate: progress,
            );
    if (result.isCancelled ||
        nodeLimitReached ||
        (maxNodes != null && result.knodes * 1000 >= maxNodes)) {
      throw const _ReportPositionPreempted();
    }
    if (result.fen != fen || !result.fromWhitePerspective) {
      throw StateError(
        'Stockfish returned a different position or perspective',
      );
    }
    final lines = <GameReportLine>[
      for (final pv in result.pvs)
        if (pv.moves.trim().isNotEmpty)
          GameReportLine(
            moves: List<String>.unmodifiable(
              pv.moves
                  .trim()
                  .split(_reportWhitespace)
                  .where((move) => move.isNotEmpty),
            ),
            depth: result.depth,
            centipawns: pv.isMate ? null : pv.cp,
            mate: pv.isMate ? pv.mate : null,
          ),
    ];
    if (lines.isEmpty) {
      throw StateError('Stockfish returned no principal variation');
    }
    return GameReportPosition(
      fen: fen,
      lines: List.unmodifiable(lines),
      search: GameReportSearchEvidence(
        // Identifies the actual local engine session without inventing a version
        // (the browser and native binaries need not have the same version).
        engineId: 'local-stockfish-session:$_ownerId',
        searchId: searchId,
        complete: true,
      ),
    );
  }

  void _fail(String message) {
    _setState(
      GameReportState(status: GameReportStatus.failed, message: message),
    );
  }

  /// Pushes a running-progress update. Refuses to move the bar backwards and
  /// drops only exact-duplicate writes, so the bar streams forward as fast as
  /// the engine reports while ignoring node callbacks that arrive after a
  /// cancel/supersede.
  void _reportProgress({
    required int generation,
    required double progress,
    required int completedPositions,
    required int totalPositions,
    required String message,
  }) {
    if (_disposed || generation != _generation) return;
    final nextProgress = math.max(progress, _state.progress);
    final advanced = nextProgress > _state.progress;
    if (!advanced && message == _state.message) return;
    final next = GameReportState(
      status: GameReportStatus.running,
      progress: nextProgress,
      completedPositions: completedPositions,
      totalPositions: totalPositions,
      message: message,
    );
    if (!_state.isRunning) {
      _setState(next);
      return;
    }
    _state = next;
    _notifyProgress();
  }

  /// Tells listeners about a progress-only change: at once when they have not
  /// heard one for [progressNotifyInterval], otherwise once that interval is
  /// up, with whatever [state] holds then.
  void _notifyProgress() {
    if (_progressNotifyCooldown != null) {
      _progressNotifyPending = true;
      return;
    }
    notifyListeners();
    _startProgressNotifyCooldown();
  }

  void _startProgressNotifyCooldown() {
    _progressNotifyCooldown = Timer(progressNotifyInterval, () {
      _progressNotifyCooldown = null;
      if (_disposed || !_progressNotifyPending) return;
      _progressNotifyPending = false;
      notifyListeners();
      _startProgressNotifyCooldown();
    });
  }

  void _cancelProgressNotify() {
    _progressNotifyCooldown?.cancel();
    _progressNotifyCooldown = null;
    _progressNotifyPending = false;
  }

  void _setState(GameReportState value) {
    if (_disposed) return;
    _cancelProgressNotify();
    _state = value;
    notifyListeners();
  }

  @override
  void dispose() {
    _disposed = true;
    _generation++;
    _cancelProgressNotify();
    _stopRemoteProgress();
    unawaited(_stockfish.cancelEvaluationsForOwner(_ownerId));
    super.dispose();
  }
}

final RegExp _reportWhitespace = RegExp(r'\s+');

class _ReportPositionPreempted implements Exception {
  const _ReportPositionPreempted();
}

String gameReportFingerprint(ChessGame game) =>
    '${game.startingFen}|${game.mainline.map((move) => move.uci).join(' ')}';

List<String> gameReportFens(ChessGame game) => List<String>.unmodifiable([
  game.startingFen,
  ...game.mainline.map((move) => move.fen),
]);

/// Validates score, effective-depth batch, legal PVs and distinct legal roots.
/// Optional metadata is not invented for old cache entries. Native exceptional
/// praise and confirmations explicitly require it at their trust boundary.
bool gameReportSnapshotIsCoherent(
  GameReportPosition position, {
  int minDepth = 1,
  bool requireNative = false,
}) {
  if (position.lines.isEmpty || position.uncertainty != null) return false;
  final search = position.search;
  if ((requireNative && search == null) ||
      (search != null &&
          (!search.complete ||
              search.engineId.isEmpty ||
              search.searchId.isEmpty))) {
    return false;
  }
  try {
    final start = Chess.fromSetup(Setup.parseFen(position.fen));
    if (start.isGameOver) {
      final terminal = terminalGameReportPosition(position.fen)!;
      return position.lines.length == 1 &&
          position.bestLine.moves.isEmpty &&
          position.bestLine.centipawns == terminal.bestLine.centipawns &&
          position.bestLine.mate == terminal.bestLine.mate;
    }
    final depth = position.bestLine.depth;
    if (depth < minDepth) return false;
    final roots = <String>{};
    for (final line in position.lines) {
      if (line.depth != depth ||
          line.moves.isEmpty ||
          (line.centipawns == null) == (line.mate == null) ||
          line.mate == 0 ||
          !roots.add(line.moves.first)) {
        return false;
      }
      Position pos = start;
      for (final uci in line.moves) {
        final move = NormalMove.fromUci(uci);
        if (!pos.isLegal(move)) return false;
        pos = pos.play(move);
      }
      if (pos.isCheckmate) {
        final whiteWon = pos.turn == Side.black;
        if (line.mate == null || (line.mate! > 0) != whiteWon) return false;
      } else if (pos.isGameOver &&
          (line.mate != null || line.centipawns != 0)) {
        return false;
      }
    }
    return true;
  } catch (_) {
    return false;
  }
}

/// Only subtract scores measured in ONE root's completed search snapshot.
GameReportRootComparison? gameReportRootComparison({
  required GameReportPosition position,
  required String playedUci,
  required bool isWhite,
}) {
  if (position.lines.length < 2 || !gameReportSnapshotIsCoherent(position)) {
    return null;
  }
  final sign = isWhite ? 1 : -1;
  if (position.lines.any(
    (line) =>
        (gameReportWinPercentage(line) -
                gameReportWinPercentage(position.bestLine)) *
            sign >
        0.01,
  )) {
    return null;
  }
  GameReportLine? played;
  GameReportLine? alternative;
  for (final line in position.lines) {
    if (line.moves.first == playedUci) {
      played = line;
    } else if (alternative == null ||
        gameReportWinPercentage(line) * sign >
            gameReportWinPercentage(alternative) * sign) {
      alternative = line;
    }
  }
  if (played == null || alternative == null) return null;
  return GameReportRootComparison(
    played: played,
    alternative: alternative,
    playedLossPp:
        (gameReportWinPercentage(played) -
            gameReportWinPercentage(position.bestLine)) *
        sign,
    alternativeGapPp:
        (gameReportWinPercentage(played) -
            gameReportWinPercentage(alternative)) *
        sign,
  );
}

bool _reportScoresConflict(GameReportLine a, GameReportLine b, bool white) {
  final x = gameReportWinPercentage(a) * (white ? 1 : -1) + (white ? 0 : 100);
  final y = gameReportWinPercentage(b) * (white ? 1 : -1) + (white ? 0 : 100);
  // Magnitudes inside one saturated outcome are not independent contradictions.
  if ((x >= kBandCompetitiveMax && y >= kBandCompetitiveMax) ||
      (x <= kBandWorseMax && y <= kBandWorseMax)) {
    return false;
  }
  if ((x >= kBandCompetitiveMax &&
          y < kBandCompetitiveMax - kBandHysteresisPp) ||
      (y >= kBandCompetitiveMax &&
          x < kBandCompetitiveMax - kBandHysteresisPp) ||
      (x <= kBandWorseMax && y > kBandWorseMax + kBandHysteresisPp) ||
      (y <= kBandWorseMax && x > kBandWorseMax + kBandHysteresisPp)) {
    return true;
  }
  return (x - y).abs() >= 10;
}

bool gameReportMoveNeedsConfirmation({
  required int index,
  required ChessGame game,
  required List<GameReportPosition> positions,
}) {
  if (index < 0 ||
      index + 1 >= positions.length ||
      index >= game.mainline.length) {
    return false;
  }
  final before = positions[index], after = positions[index + 1];
  if (before.lines.isEmpty || after.lines.isEmpty) return false;
  final move = game.mainline[index];
  final white = move.turn == ChessColor.white;
  for (final line in before.lines) {
    if (line.moves.isNotEmpty && line.moves.first == move.uci) {
      return _reportScoresConflict(line, after.bestLine, white);
    }
  }
  // A child claiming a substantially better outcome than the parent's best
  // also signals incompatible search horizons. A normal inferior move does not.
  final delta =
      (gameReportWinPercentage(after.bestLine) -
          gameReportWinPercentage(before.bestLine)) *
      (white ? 1 : -1);
  return delta > 0 &&
      _reportScoresConflict(before.bestLine, after.bestLine, white);
}

GameReportPosition _uncertainReportPosition(
  GameReportPosition position,
  String reason,
) => GameReportPosition(
  fen: position.fen,
  lines: position.lines,
  search: position.search,
  uncertainty: reason,
);

/// Candidate-only consistency pass. The adapter owns stopping the actual engine
/// at request time/node limits; this layer independently bounds count, depth,
/// elapsed time, cancellation and late writes. No partial pair is committed.
/// Official-source reports MUST NOT be sent through this native controller.
Future<List<GameReportPosition>> confirmGameReportConsistency({
  required ChessGame game,
  required List<GameReportPosition> positions,
  required GameReportConfirmationEvaluator evaluate,
  required bool Function() isCancelled,
  Future<void> Function()? cancelSearch,
  GameReportConfirmationBudget budget = const GameReportConfirmationBudget(),
}) async {
  final result = List<GameReportPosition>.of(positions);
  final fens = gameReportFens(game);
  if (result.length != fens.length) {
    throw ArgumentError('Confirmation requires every game position');
  }
  final totalTime = Stopwatch()..start();
  var conflicts = 0;
  for (var i = 0; i < game.mainline.length; i++) {
    if (isCancelled()) break;
    final contradictory = gameReportMoveNeedsConfirmation(
      index: i,
      game: game,
      positions: result,
    );
    final critical = _nativeCriticalCandidate(i, game, result);
    final criticalNeedsDepth =
        critical &&
        [i - 1, i, i + 1].any(
          (n) =>
              terminalGameReportPosition(result[n].fen) == null &&
              !gameReportSnapshotIsCoherent(
                result[n],
                minDepth: 18,
                requireNative: true,
              ),
        );
    if (!contradictory && !criticalNeedsDepth) continue;
    if (conflicts >= budget.maxConflicts ||
        totalTime.elapsed >= budget.maxTimeTotal) {
      result[i] = _uncertainReportPosition(
        result[i],
        'native_confirmation_report_budget',
      );
      continue;
    }
    conflicts++;
    final conflictTime = Stopwatch()..start();
    var searches = 0;
    var resolved = false;
    var reason = 'native_confirmation_unresolved';
    Future<GameReportPosition?> search(int positionIndex, int depth) async {
      final terminal = terminalGameReportPosition(fens[positionIndex]);
      if (terminal != null) return terminal;
      if (isCancelled() || searches >= budget.maxSearchesPerConflict) {
        return null;
      }
      final remaining = [
        budget.maxTimePerSearch,
        budget.maxTimePerConflict - conflictTime.elapsed,
        budget.maxTimeTotal - totalTime.elapsed,
      ].reduce((a, b) => a < b ? a : b);
      if (remaining <= Duration.zero || budget.maxNodesPerSearch <= 0) {
        return null;
      }
      searches++;
      var finished = false;
      try {
        final cancellation = Future<GameReportPosition>(() async {
          while (!finished) {
            if (isCancelled()) {
              throw StateError('Native confirmation cancelled');
            }
            await Future<void>.delayed(const Duration(milliseconds: 25));
          }
          throw StateError('Native confirmation finished');
        });
        final candidate = await Future.any([
          evaluate(
            GameReportConfirmationRequest(
              fen: fens[positionIndex],
              depth: depth,
              multiPv: 3,
              maxNodes: budget.maxNodesPerSearch,
              maxTime: remaining,
            ),
          ),
          cancellation,
        ]).timeout(remaining);
        if (isCancelled()) return null;
        if (candidate.fen != fens[positionIndex] ||
            !gameReportSnapshotIsCoherent(
              candidate,
              minDepth: depth,
              requireNative: true,
            )) {
          reason = 'native_confirmation_invalid_snapshot';
          return null;
        }
        return candidate;
      } on TimeoutException {
        reason = 'native_confirmation_timeout';
        return null;
      } catch (_) {
        reason = 'native_confirmation_search_unavailable';
        return null;
      } finally {
        finished = true;
        if (reason == 'native_confirmation_timeout' || isCancelled()) {
          try {
            await cancelSearch?.call().timeout(
              const Duration(milliseconds: 800),
            );
          } catch (_) {
            // Stop acknowledgement is bounded too. Never accept the late search.
          }
        }
      }
    }

    for (final depth in budget.depths) {
      // Hard ceiling, even if a caller supplies an accidental global-depth plan.
      if (depth < 18 || depth > 20 || isCancelled()) continue;
      // Reuse a genuine final snapshot from THIS report when it already meets
      // the confirmation depth. Re-searching it spends budget without adding
      // evidence, and may replace a completed batch with a truncated iteration.
      final parent =
          gameReportSnapshotIsCoherent(
                result[i],
                minDepth: depth,
                requireNative: true,
              )
              ? result[i]
              : await search(i, depth);
      if (parent == null) break;
      final child =
          gameReportSnapshotIsCoherent(
                result[i + 1],
                minDepth: depth,
                requireNative: true,
              )
              ? result[i + 1]
              : await search(i + 1, depth);
      if (child == null) break;
      if (parent.search?.engineId != child.search?.engineId &&
          terminalGameReportPosition(child.fen) == null) {
        reason = 'native_confirmation_engine_mismatch';
        break;
      }
      final trial = List<GameReportPosition>.of(result);
      trial[i] = parent;
      trial[i + 1] = child;
      if (criticalNeedsDepth) {
        final pre =
            gameReportSnapshotIsCoherent(
                  result[i - 1],
                  minDepth: depth,
                  requireNative: true,
                )
                ? result[i - 1]
                : await search(i - 1, depth);
        if (pre == null) break;
        trial[i - 1] = pre;
      }
      if (!gameReportMoveNeedsConfirmation(
            index: i,
            game: game,
            positions: trial,
          ) &&
          (!criticalNeedsDepth ||
              !gameReportMoveNeedsConfirmation(
                index: i - 1,
                game: game,
                positions: trial,
              ))) {
        if (criticalNeedsDepth) result[i - 1] = trial[i - 1];
        result[i] = parent;
        result[i + 1] = child;
        resolved = true;
        break;
      }
    }
    if (isCancelled()) break;
    if (!resolved) result[i] = _uncertainReportPosition(result[i], reason);
  }
  // Later adjacent confirmations may revise a shared anchor. Never let such a
  // revision silently reintroduce a formerly resolved praise contradiction.
  if (!isCancelled()) {
    for (var i = 0; i < game.mainline.length; i++) {
      if (result[i].uncertainty == null &&
          gameReportMoveNeedsConfirmation(
            index: i,
            game: game,
            positions: result,
          )) {
        result[i] = _uncertainReportPosition(
          result[i],
          'native_confirmation_adjacent_conflict',
        );
      }
    }
  }
  return result;
}

bool _nativeCriticalCandidate(
  int index,
  ChessGame game,
  List<GameReportPosition> positions,
) {
  if (index < 1 ||
      index + 1 >= positions.length ||
      positions[index].lines.isEmpty ||
      positions[index + 1].lines.isEmpty) {
    return false;
  }
  if (lichessJudgementForReportMove(
        index: index - 1,
        game: game,
        positions: positions,
      ) !=
      LichessJudgement.blunder) {
    return false;
  }
  final move = game.mainline[index];
  final white = move.turn == ChessColor.white;
  final win = gameReportWinPercentage(positions[index].bestLine);
  if ((white ? win : 100 - win) < kBandCompetitiveMax - kBandHysteresisPp) {
    return false;
  }
  return isMeaningfulBrilliantInvestment(
    positions[index].fen,
    move.uci,
    positions[index + 1].bestLine.moves,
  );
}

/// Native three-position exception. This never creates official provenance and
/// does not relax the separate verified-Lichess adapter's quality policy.
String nativeCriticalPunishmentReason({
  required int index,
  required ChessGame game,
  required List<GameReportPosition> positions,
  required GameMoveClassification? previous,
}) {
  if (index < 1 ||
      index + 1 >= positions.length ||
      index >= game.mainline.length ||
      previous != GameMoveClassification.blunder) {
    return 'preceding_native_blunder_not_verified';
  }
  final fens = gameReportFens(game);
  final pre = positions[index - 1],
      root = positions[index],
      after = positions[index + 1];
  for (final n in [index - 1, index, index + 1]) {
    final p = positions[n];
    if (p.fen != fens[n]) return 'native_position_mismatch';
    if (terminalGameReportPosition(p.fen) != null &&
        !gameReportSnapshotIsCoherent(p)) {
      return 'native_terminal_mismatch';
    }
    if (terminalGameReportPosition(p.fen) == null &&
        !gameReportSnapshotIsCoherent(p, minDepth: 18, requireNative: true)) {
      return 'native_quality_not_verified';
    }
    if (terminalGameReportPosition(p.fen) == null &&
        p.search?.engineId != pre.search?.engineId) {
      return 'native_engine_mismatch';
    }
  }
  if (lichessJudgementForReportMove(
        index: index - 1,
        game: game,
        positions: positions,
      ) !=
      LichessJudgement.blunder) {
    return 'preceding_native_blunder_not_verified';
  }
  final move = game.mainline[index];
  final white = move.turn == ChessColor.white;
  double mover(GameReportLine line) =>
      white
          ? gameReportWinPercentage(line)
          : 100 - gameReportWinPercentage(line);
  if (mover(pre.bestLine) >= kBandCompetitiveMax - kBandHysteresisPp) {
    return 'pre_blunder_already_winning_or_boundary';
  }
  if (gameReportMoveNeedsConfirmation(
        index: index - 1,
        game: game,
        positions: positions,
      ) ||
      gameReportMoveNeedsConfirmation(
        index: index,
        game: game,
        positions: positions,
      )) {
    return 'native_outcome_conflict';
  }
  if (mover(root.bestLine) < kBandBetterMax ||
      mover(after.bestLine) < kBandBetterMax ||
      mover(after.bestLine) - mover(root.bestLine) < -2) {
    return 'native_win_not_retained';
  }
  final comparison = gameReportRootComparison(
    position: root,
    playedUci: move.uci,
    isWhite: white,
  );
  if (comparison == null ||
      comparison.playedLossPp < -kBrilliantMaxLossPp ||
      comparison.alternativeGapPp < kBrilliantMinAlternativeGapPp) {
    return 'not_engine_best_or_insufficient_moat';
  }
  if (root.lines.any(
    (l) =>
        l.moves.first != move.uci &&
        mover(l) >= kBandCompetitiveMax - kBandHysteresisPp,
  )) {
    return 'winning_or_boundary_alternative';
  }
  if (move.san.contains('=') ||
      isReportLikelyOpeningBookForBrilliant(index, game)) {
    return 'opening_or_promotion';
  }
  final facts = describeMove(
    beforeFen: root.fen,
    playedUci: move.uci,
    previousUci: game.mainline[index - 1].uci,
  );
  if (facts.isForcedOrRoutine ||
      isSimpleReportRecapture(
        pre.fen,
        game.mainline[index - 1].uci,
        move.uci,
      )) {
    return 'routine_or_forced';
  }
  final continuation = comparison.played.moves.skip(1).toList();
  if (!isMeaningfulBrilliantInvestment(root.fen, move.uci, continuation)) {
    return 'sacrifice_not_verified';
  }
  if (!brilliantContinuationPersists(
    beforeFen: root.fen,
    playedUci: move.uci,
    continuationAfterMove: continuation,
    afterWin: gameReportWinPercentage(after.bestLine),
    isWhite: white,
  )) {
    return 'continuation_not_verified';
  }
  return 'verified_native_critical_punishment';
}

GameReportPosition? terminalGameReportPosition(String fen) {
  try {
    final position = Chess.fromSetup(Setup.parseFen(fen));
    if (!position.isGameOver) return null;
    if (position.isCheckmate) {
      final whiteWon = position.turn == Side.black;
      return GameReportPosition(
        fen: fen,
        lines: [
          GameReportLine(moves: const [], depth: 0, mate: whiteWon ? 1 : -1),
        ],
      );
    }
    return GameReportPosition(
      fen: fen,
      lines: const [GameReportLine(moves: [], depth: 0, centipawns: 0)],
    );
  } catch (_) {
    return null;
  }
}

double gameReportWinPercentage(GameReportLine line) {
  final mate = line.mate;
  if (mate != null) return mate > 0 ? 100 : 0;
  final cp = (line.centipawns ?? 0).clamp(-1000, 1000);
  final winChances = 2 / (1 + math.exp(-0.00368208 * cp)) - 1;
  return 50 + 50 * winChances;
}

GameAnalysisReport buildGameAnalysisReport({
  required ChessGame game,
  required String fingerprint,
  required List<GameReportPosition> positions,
  int? whiteRating,
  int? blackRating,

  /// Database game count per move index, or null where it was not looked up.
  List<int?>? bookGameCounts,
  GameReportEvidencePolicy evidencePolicy = GameReportEvidencePolicy.native,
}) {
  if (positions.length != game.mainline.length + 1) {
    throw ArgumentError('A report needs one evaluation per game position');
  }
  final winPercentages = positions
      .map((position) => gameReportWinPercentage(position.bestLine))
      .toList(growable: false);
  final moves = <GameReportMove>[];
  // Sequential: some tags depend on the previous half-move's classification.
  GameMoveClassification? previousClassification;
  for (var i = 0; i < game.mainline.length; i++) {
    final move = game.mainline[i];
    final before = positions[i];
    final after = positions[i + 1];
    final classification = classifyGameReportMove(
      index: i,
      game: game,
      positions: positions,
      winPercentages: winPercentages,
      previousMoveClassification: previousClassification,
      evidencePolicy: evidencePolicy,
      bookGameCount:
          bookGameCounts != null && i < bookGameCounts.length
              ? bookGameCounts[i]
              : null,
    );
    previousClassification = classification;
    moves.add(
      GameReportMove(
        ply: i + 1,
        san: move.san,
        uci: move.uci,
        isWhite: move.turn == ChessColor.white,
        classification: classification,
        evaluation: after.bestLine,
        bestAlternative: _bestAlternative(before, move.uci),
      ),
    );
  }
  final accuracy = computeGameReportAccuracy(winPercentages);
  final ratings = computeGameReportEstimatedRatings(
    positions,
    whiteRating: whiteRating,
    blackRating: blackRating,
  );
  return GameAnalysisReport(
    fingerprint: fingerprint,
    positions: List.unmodifiable(positions),
    moves: List.unmodifiable(moves),
    whiteAccuracy: accuracy.white,
    blackAccuracy: accuracy.black,
    whiteEstimatedRating: ratings?.white,
    blackEstimatedRating: ratings?.black,
    generatedAt: DateTime.now(),
  );
}

String? _bestAlternative(GameReportPosition position, String playedMove) {
  for (final line in position.lines) {
    if (line.moves.isNotEmpty && line.moves.first != playedMove) {
      return line.moves.first;
    }
  }
  return null;
}

/// Whether a move needs MultiPV refinement (PV1 vs PV2 for specials / Best).
bool gameReportMoveNeedsMultiPv({
  required int index,
  required ChessGame game,
  required List<GameReportPosition> positions,
  required List<double> winPercentages,
}) {
  final move = game.mainline[index];
  final before = positions[index];
  final isWhite = move.turn == ChessColor.white;
  final moverChange =
      (winPercentages[index + 1] - winPercentages[index]) * (isWhite ? 1 : -1);
  final playedIsBest =
      before.bestLine.moves.isNotEmpty &&
      before.bestLine.moves.first == move.uci;
  return playedIsBest || moverChange >= -2;
}

/// Classifies a mainline move into our [GameMoveClassification] set.
///
/// Two halves, deliberately kept apart. The praise — Brilliant, Great, Best and
/// Book — is ours, and it reasons in win-percentage points from
/// [gameReportWinPercentage] plus board facts. The damage — `?!`, `?`, `??` — is
/// lichess's, judged in winning chances by [lichessJudgementForReportMove], with
/// Missed Win as the one label layered over it. Ordinary accurate play returns
/// null.
GameMoveClassification? classifyGameReportMove({
  required int index,
  required ChessGame game,
  required List<GameReportPosition> positions,
  required List<double> winPercentages,
  GameMoveClassification? previousMoveClassification,
  int? bookGameCount,
  GameReportEvidencePolicy evidencePolicy = GameReportEvidencePolicy.native,
}) => applyBookMoveOverride(
  _classifyGameReportMoveCore(
    index: index,
    game: game,
    positions: positions,
    winPercentages: winPercentages,
    previousMoveClassification: previousMoveClassification,
    evidencePolicy: evidencePolicy,
  ),
  bookGameCount,
);

/// Replaces a non-damaging label with Book when the database has seen the move
/// often enough for it to be theory.
///
/// Theory is not a decision the player found at the board, so it earns no
/// praise — Brilliant, Great and Best all give way. Errors do not: a popular
/// move can still be a trap a hundred players have fallen into, so Inaccuracy,
/// Mistake, Blunder and Missed Win always outrank Book.
GameMoveClassification? applyBookMoveOverride(
  GameMoveClassification? classification,
  int? bookGameCount,
) {
  if (bookGameCount == null || bookGameCount < kBookMoveMinGames) {
    return classification;
  }
  if (classification != null && classification.isNegative) {
    return classification;
  }
  return GameMoveClassification.bookMove;
}

GameMoveClassification? _classifyGameReportMoveCore({
  required int index,
  required ChessGame game,
  required List<GameReportPosition> positions,
  required List<double> winPercentages,
  GameMoveClassification? previousMoveClassification,
  GameReportEvidencePolicy evidencePolicy = GameReportEvidencePolicy.native,
}) {
  final nativePolicy = evidencePolicy == GameReportEvidencePolicy.native;
  final move = game.mainline[index];
  final before = positions[index];
  final isWhite = move.turn == ChessColor.white;
  final beforeWin = winPercentages[index];
  final afterWin = winPercentages[index + 1];

  // Mover ΔWin% (pp). Negative = lost winning chances.
  var moverChange = (afterWin - beforeWin) * (isWhite ? 1 : -1);

  // A root candidate is useful only for ranking candidates in that SAME root.
  // It cannot optimistically erase damage measured in the final graph anchors.
  final comparison = gameReportRootComparison(
    position: before,
    playedUci: move.uci,
    isWhite: isWhite,
  );
  if (nativePolicy && comparison != null) {
    moverChange = math.min(moverChange, comparison.playedLossPp);
  } else if (!nativePolicy) {
    // Preserve the separately verified official-source policy. Its scalar
    // anchors and variation evidence are not native same-search snapshots.
    for (final line in before.lines) {
      if (line.moves.isEmpty || line.moves.first != move.uci) continue;
      final lineChange =
          (gameReportWinPercentage(line) - beforeWin) * (isWhite ? 1 : -1);
      moverChange = math.max(moverChange, lineChange);
      break;
    }
  }

  final playedIsBest =
      before.bestLine.moves.isNotEmpty &&
      before.bestLine.moves.first == move.uci;

  final sourceAlternatives = before.lines.where(
    (line) => line.moves.isNotEmpty && line.moves.first != move.uci,
  );
  final alternativeWin =
      nativePolicy
          ? (comparison == null
              ? null
              : gameReportWinPercentage(comparison.alternative))
          : (sourceAlternatives.isEmpty
              ? null
              : gameReportWinPercentage(sourceAlternatives.first));

  final alternativeGap =
      nativePolicy
          ? comparison?.alternativeGapPp ?? 0.0
          : alternativeWin == null
          ? 0.0
          : (afterWin - alternativeWin) * (isWhite ? 1 : -1);

  final multiLine = before.lines.length > 1;
  final simpleRecapture =
      multiLine &&
      index > 0 &&
      isSimpleReportRecapture(
        positions[index - 1].fen,
        game.mainline[index - 1].uci,
        move.uci,
      );

  // The same-search snapshot gates: a native label needs one coherent root,
  // the positions it was read in, one engine and no pending confirmation.
  final positiveEvidenceVerified =
      !nativePolicy ||
      (comparison != null &&
          before.fen ==
              (index == 0 ? game.startingFen : game.mainline[index - 1].fen) &&
          positions[index + 1].fen == move.fen &&
          (before.search == null ||
              positions[index + 1].search == null ||
              before.search!.engineId ==
                  positions[index + 1].search!.engineId) &&
          before.uncertainty == null &&
          positions[index + 1].uncertainty == null &&
          !gameReportMoveNeedsConfirmation(
            index: index,
            game: game,
            positions: positions,
          ));

  return classifyReportMoveEvidence(
    ReportMoveEvidence(
      beforeFen: before.fen,
      uci: move.uci,
      san: move.san,
      isWhite: isWhite,
      beforeWin: beforeWin,
      afterWin: afterWin,
      moverChange: moverChange,
      playedIsBest: playedIsBest,
      lineCount: before.lines.length,
      alternativeWin: alternativeWin,
      alternativeGap: alternativeGap,
      previousUci: index > 0 ? game.mainline[index - 1].uci : null,
      simpleRecapture: simpleRecapture,
      positiveEvidenceVerified: positiveEvidenceVerified,
      judgement: lichessJudgementForReportMove(
        index: index,
        game: game,
        positions: positions,
      ),
      previousMoveClassification: previousMoveClassification,
      nativePolicy: nativePolicy,
      criticalPunishmentVerified:
          nativePolicy
              ? () =>
                  nativeCriticalPunishmentReason(
                    index: index,
                    game: game,
                    positions: positions,
                    previous: previousMoveClassification,
                  ) ==
                  'verified_native_critical_punishment'
              : null,
      likelyOpeningBook:
          () => isReportLikelyOpeningBookForBrilliant(index, game),
      previousPositionWin:
          nativePolicy && index > 0
              ? gameReportWinPercentage(positions[index - 1].bestLine)
              : null,
      continuation: positions[index + 1].bestLine.moves,
    ),
  );
}

/// Everything [classifyReportMoveEvidence] reads about one move, already
/// reduced to numbers and board facts, so a caller with its own evaluations
/// (Toby's predicted moves) is judged by the very same rules as a report move.
///
/// Win percentages are White's, 0..100. The report builds this from its
/// engine positions in [classifyGameReportMove]; Toby builds it from its
/// win/draw/loss outcomes in `lib/desktop/services/toby/toby_classes.dart`.
@immutable
class ReportMoveEvidence {
  const ReportMoveEvidence({
    required this.beforeFen,
    required this.uci,
    required this.san,
    required this.isWhite,
    required this.beforeWin,
    required this.afterWin,
    required this.moverChange,
    required this.playedIsBest,
    required this.lineCount,
    required this.alternativeWin,
    required this.alternativeGap,
    required this.previousUci,
    required this.simpleRecapture,
    required this.positiveEvidenceVerified,
    required this.judgement,
    required this.likelyOpeningBook,
    this.previousMoveClassification,
    this.nativePolicy = true,
    this.criticalPunishmentVerified,
    this.previousPositionWin,
    this.continuation,
  });

  /// The position the move is played from.
  final String beforeFen;
  final String uci;
  final String san;
  final bool isWhite;

  /// White's win% before and after the move.
  final double beforeWin;
  final double afterWin;

  /// The mover's change in win% (negative = lost chances), already capped by
  /// the loss against the best line where that applies.
  final double moverChange;

  /// Whether the move is the evaluator's own first choice.
  final bool playedIsBest;

  /// How many candidate lines were evaluated in the position (MultiPV).
  final int lineCount;

  /// White's win% after the best other move, or null when there is none.
  final double? alternativeWin;

  /// The mover's margin (pp) of the played move over the best other move.
  final double alternativeGap;

  /// The move before this one, or null at the first move.
  final String? previousUci;

  /// Whether the move simply takes back what the previous move took.
  final bool simpleRecapture;

  /// The evaluator's own consistency gates for positive labels (the report's
  /// same-search snapshot checks). Errors never depend on it.
  final bool positiveEvidenceVerified;

  /// Lichess's judgment of the move, or null when lichess leaves it unmarked
  /// (including when the move is the evaluator's own choice).
  final LichessJudgement? judgement;

  /// The previous move's class, or null when unknown.
  final GameMoveClassification? previousMoveClassification;

  /// Whether the native report's own policy applies (versus a verified
  /// official source's).
  final bool nativePolicy;

  /// The native three-position Brilliant exception, asked only when positive
  /// labels are open. Null never grants it.
  final bool Function()? criticalPunishmentVerified;

  /// [isReportLikelyOpeningBookForBrilliant] for this move, asked only by the
  /// Brilliant gate.
  final bool Function() likelyOpeningBook;

  /// White's win% in the position before the previous move, for the
  /// Brilliant gate that refuses a win established before the opponent
  /// moved. Null skips that gate.
  final double? previousPositionWin;

  /// The evaluator's best line after the move. Null when the evaluator gives
  /// no line (Toby): Brilliant's multi-ply persistence check is then skipped
  /// and every other Brilliant gate still applies.
  final List<String>? continuation;
}

/// The report's classifier on [ReportMoveEvidence]: the rules of
/// [classifyGameReportMove] before the Book override, taking win percentages
/// instead of engine positions.
GameMoveClassification? classifyReportMoveEvidence(ReportMoveEvidence e) {
  final isWhite = e.isWhite;
  final beforeWin = e.beforeWin;
  final afterWin = e.afterWin;
  final moverChange = e.moverChange;
  final playedIsBest = e.playedIsBest;
  final previousMoveClassification = e.previousMoveClassification;

  final moverBefore = isWhite ? beforeWin : (100 - beforeWin);
  final moverAfter = isWhite ? afterWin : (100 - afterWin);

  // A single engine line can never support a positive label — they all have to
  // beat an alternative — so the judgment is the whole verdict here.
  if (e.lineCount <= 1) {
    return _missedOrLoss(
      judgement: e.judgement,
      moverChange: moverChange,
      moverBefore: moverBefore,
      moverAfter: moverAfter,
      previousMoveClassification: previousMoveClassification,
    );
  }

  final alternativeWin = e.alternativeWin;
  final alternativeMoverWin =
      alternativeWin == null
          ? null
          : (isWhite ? alternativeWin : (100 - alternativeWin));
  final alternativeGap = e.alternativeGap;
  final simpleRecapture = e.simpleRecapture;

  // ── Steps 2–3: board facts and outcome-band context ────────────────────
  // Derived from the FENs alone, so re-tuning the rules below never needs a
  // fresh engine run.
  final facts = describeMove(
    beforeFen: e.beforeFen,
    playedUci: e.uci,
    previousUci: e.previousUci,
  );

  // Routine and forced moves veto *positive* labels only. They must still fall
  // through to the judgment — an obvious-looking move can be an inaccuracy or
  // worse, and returning "no symbol" here would hide it.
  var positiveLabelsEligible =
      !facts.isForcedOrRoutine &&
      !simpleRecapture &&
      e.positiveEvidenceVerified;

  // Routine material recovery: taking a loose or already-committed unit while
  // conceding nothing, in a position the capture does not actually change.
  // Material balance alone is never the test — a deficit can be real
  // compensation — so board evidence is combined with band and win% movement.
  final routineMaterialRecovery =
      facts.isBoardLevelMaterialRecovery &&
      !escapesClearlyLosingBand(
        moverBefore: moverBefore,
        moverAfter: moverAfter,
      ) &&
      outcomeBandFor(moverAfter).index <= outcomeBandFor(moverBefore).index &&
      moverChange < kRoutinePraiseMinWinGainPp;
  if (routineMaterialRecovery) positiveLabelsEligible = false;

  // Praise floor: below it, an ordinary capture, recapture or retreat has to
  // earn its symbol with a real winning-chance gain or by escaping the
  // clearly-losing band.
  //
  // Scoped to Great and Best only, matching the rule as written. It does not
  // currently change Brilliant either way: [verifyBrilliantMove] independently
  // requires the mover to sit near or above equality after the move, so a !!
  // can never reach this band. That also means a genuine *defensive* brilliancy
  // in a losing position is unreachable today — a known gap, tracked separately
  // rather than papered over here.
  var greatAndBestEligible = positiveLabelsEligible;

  // Once the played move and the first real alternative both keep a clearly
  // won position clearly won, their gap is conversion noise rather than a
  // prestigious decision. Brilliant remains separate: an independently
  // verified exceptional idea may still qualify on its own evidence.
  final saturatedWinningConversion =
      moverBefore >= kBandBetterMax &&
      moverAfter >= kBandBetterMax &&
      alternativeMoverWin != null &&
      alternativeMoverWin >= kBandBetterMax;
  if (saturatedWinningConversion) greatAndBestEligible = false;

  // Do not let routine captures inherit the prestige of the tactic that made
  // them possible. A capture can still earn praise in a competitive position,
  // by crossing an outcome band, or by producing a substantial win% gain.
  final beforeBand = outcomeBandFor(moverBefore);
  final afterBand = outcomeBandFor(moverAfter);
  final routineConversionCapture =
      facts.isCapture &&
      beforeBand == afterBand &&
      beforeBand != OutcomeBand.competitive &&
      moverChange < kRoutinePraiseMinWinGainPp;
  if (routineConversionCapture) greatAndBestEligible = false;

  if (moverAfter <= kPositivePraiseWinFloorPp &&
      (facts.isCapture || facts.isRoutineRetreat || facts.isForcedRecapture)) {
    final earnsException =
        moverChange >= kRoutinePraiseMinWinGainPp ||
        escapesClearlyLosingBand(
          moverBefore: moverBefore,
          moverAfter: moverAfter,
        );
    if (!earnsException) greatAndBestEligible = false;
  }

  // ── Steps 4–7: positive labels ─────────────────────────────────────────
  if (positiveLabelsEligible) {
    if (e.criticalPunishmentVerified?.call() ?? false) {
      return GameMoveClassification.brilliant;
    }
    // Brilliant (!!): engine-best/tied + genuine material investment +
    // multi-ply persistence + exclusions. An immediate one-reply sacrifice
    // alone is not enough — ordinary gambits and accepted pawn offers stay
    // untagged.
    // A newly winning reply to a native blunder must satisfy the complete
    // three-position gate, not fall through its quality/necessity veto via
    // the ordinary two-position verifier at the winning-band boundary.
    final requiresCriticalEvidence =
        e.nativePolicy &&
        previousMoveClassification == GameMoveClassification.blunder &&
        (moverBefore >= kBandCompetitiveMax - kBandHysteresisPp ||
            moverAfter >= kBandCompetitiveMax - kBandHysteresisPp);
    if (!requiresCriticalEvidence && verifyBrilliantEvidence(e, facts: facts)) {
      return GameMoveClassification.brilliant;
    }

    // Great: near-best — the only reliable move (meaningful MultiPV gap), a
    // decisive outcome swing, engine-top punishment of the opponent's error,
    // a defensive save, or a clean advantage conversion where natural
    // alternatives slip. Defensive saves may still sit under 50% after the
    // move (partial recovery); other paths keep the losing/alt-crushing veto.
    if (greatAndBestEligible && moverChange >= -2 && alternativeWin != null) {
      final defensiveSave = _isDefensiveSave(
        playedIsBest: playedIsBest,
        moverBefore: moverBefore,
        moverAfter: moverAfter,
        alternativeGap: alternativeGap,
      );
      final notLosingOrCrushing =
          !_isLosingOrAlternateCrushing(
            afterWin: afterWin,
            alternativeWin: alternativeWin,
            isWhite: isWhite,
          );
      if (defensiveSave || notLosingOrCrushing) {
        final onlyGoodMove = alternativeGap >= kGreatOnlyGoodMoveGapPp;
        final outcomeSwing = _hasChangedGameOutcome(
          beforeWin: beforeWin,
          afterWin: afterWin,
          isWhite: isWhite,
          moverChange: moverChange,
        );
        final punishError =
            playedIsBest &&
            (previousMoveClassification == GameMoveClassification.blunder ||
                previousMoveClassification == GameMoveClassification.mistake);
        final advantageConversion = _isAdvantageConversion(
          playedIsBest: playedIsBest,
          moverBefore: moverBefore,
          moverAfter: moverAfter,
          alternativeMoverWin: alternativeMoverWin!,
          alternativeGap: alternativeGap,
        );
        if (defensiveSave ||
            (notLosingOrCrushing &&
                (onlyGoodMove ||
                    outcomeSwing ||
                    punishError ||
                    advantageConversion))) {
          return GameMoveClassification.bestMove;
        }
      }
    }

    // Best: being PV1 is not sufficient on its own. The next playable
    // alternative has to be meaningfully worse, and the position has to still
    // be contested — unless the move is itself a substantial defensive
    // recovery.
    if (greatAndBestEligible && playedIsBest && moverChange >= -2) {
      final band = outcomeBandFor(moverBefore);
      final contested =
          band == OutcomeBand.competitive ||
          band == OutcomeBand.worse ||
          band == OutcomeBand.better;
      final recovers = escapesClearlyLosingBand(
        moverBefore: moverBefore,
        moverAfter: moverAfter,
      );
      final hasMoat =
          alternativeWin == null || alternativeGap >= kBestRequiredPvMoatPp;
      if ((contested || recovers) && hasMoat) {
        return GameMoveClassification.goodMove;
      }
    }
  }

  // ── Steps 8–11 ─────────────────────────────────────────────────────────
  return _missedOrLoss(
    judgement: e.judgement,
    moverChange: moverChange,
    moverBefore: moverBefore,
    moverAfter: moverAfter,
    previousMoveClassification: previousMoveClassification,
  );
}

/// Lichess's verdict for mainline move [index] — the sole source of `?!`, `?`
/// and `??`. Null means lichess would leave the move unmarked.
///
/// Both scores come from the engine's first line, White-relative, exactly as
/// `AnalysisBuilder.makeInfos` feeds `Advice`. See [lichessAdvice] for the rules
/// and for the one deviation (lichess measures move one against a fixed +0.15
/// because fishnet never evaluates the starting position; we have that
/// evaluation, so we use it).
LichessJudgement? lichessJudgementForReportMove({
  required int index,
  required ChessGame game,
  required List<GameReportPosition> positions,
}) {
  if (index < 0 || index >= game.mainline.length) return null;
  if (index + 1 >= positions.length) return null;
  final move = game.mainline[index];
  final before = positions[index].bestLine;
  final after = positions[index + 1].bestLine;
  return lichessAdvice(
    previous: EngineScore.fromLine(
      centipawns: before.centipawns,
      mate: before.mate,
    ),
    current: EngineScore.fromLine(
      centipawns: after.centipawns,
      mate: after.mate,
    ),
    moverIsWhite: move.turn == ChessColor.white,
    engineBestUci: before.moves.isEmpty ? null : before.moves.first,
    playedUci: move.uci,
  );
}

/// The negative half of the verdict: lichess's judgment, with ChessEver's
/// decided-outcome amnesty and Missed Win layered on top of it.
///
/// The port remains the source of thresholds and severity. The one deliberate
/// product overlay is that a mover who remains at 77 or higher, or at the
/// losing-side ceiling corresponding to -2.90 pawns or lower, receives no
/// negative symbol. The winning-side bound stays roughly +3.3; the losing-side
/// bound is independent, keeping further deterioration silent once already lost.
GameMoveClassification? _missedOrLoss({
  required LichessJudgement? judgement,
  required double moverChange,
  required double moverBefore,
  required double moverAfter,
  required GameMoveClassification? previousMoveClassification,
}) {
  final retainedDecisiveWin =
      moverBefore >= kDecisiveWinNoErrorFloorPp &&
      moverAfter >= kDecisiveWinNoErrorFloorPp;
  final retainedDecisiveLoss =
      moverBefore <= kDecisiveLossNoErrorCeilingPp &&
      moverAfter <= kDecisiveLossNoErrorCeilingPp;
  if (retainedDecisiveWin || retainedDecisiveLoss) {
    return null;
  }

  if (judgement == null) return null;

  // ── Missed Win ─────────────────────────────────────────────────────────
  // Ours, not lichess's, and deliberately gated behind a judgment: it only ever
  // *renames* an error lichess already found, so the set of moves carrying a
  // negative symbol stays exactly lichess's set. A missed conversion after the
  // opponent's blunder, then throwing a clear win outright.
  if (previousMoveClassification == GameMoveClassification.blunder &&
      moverChange < -5 &&
      moverBefore >= 60) {
    return GameMoveClassification.missedWin;
  }
  if (moverBefore >= 75 && moverAfter <= 55 && moverChange <= -15) {
    return GameMoveClassification.missedWin;
  }

  return switch (judgement) {
    LichessJudgement.inaccuracy => GameMoveClassification.inaccuracy,
    LichessJudgement.mistake => GameMoveClassification.mistake,
    LichessJudgement.blunder => GameMoveClassification.blunder,
  };
}

/// Losing after the move, or the unplayed line was already a forced win.
bool _isLosingOrAlternateCrushing({
  required double afterWin,
  required double alternativeWin,
  required bool isWhite,
}) {
  final losing = isWhite ? afterWin < 50 : afterWin > 50;
  final altCrushing = isWhite ? alternativeWin > 97 : alternativeWin < 3;
  return losing || altCrushing;
}

/// Crossed the 50% line with a ≥10pp gain for the mover.
bool _hasChangedGameOutcome({
  required double beforeWin,
  required double afterWin,
  required bool isWhite,
  required double moverChange,
}) {
  if (moverChange <= 10) return false;
  return (beforeWin < 50 && afterWin > 50) || (beforeWin > 50 && afterWin < 50);
}

/// Near-best resource that lifts the mover out of a lost or clearly-worse
/// position while alternatives remain meaningfully inferior.
///
/// Stronger than Best's "recovers" path: requires engine-top play plus a
/// gap under the Great only-reliable bar so ordinary defensive Best moves
/// stay ★ rather than !.
bool _isDefensiveSave({
  required bool playedIsBest,
  required double moverBefore,
  required double moverAfter,
  required double alternativeGap,
}) {
  if (!playedIsBest) return false;
  if (alternativeGap < kGreatSupportingPathMinGapPp) return false;
  final beforeBand = outcomeBandFor(moverBefore);
  final afterBand = outcomeBandFor(moverAfter);
  final savedFromLosing = escapesClearlyLosingBand(
    moverBefore: moverBefore,
    moverAfter: moverAfter,
  );
  final climbedFromWorse =
      beforeBand == OutcomeBand.worse &&
      afterBand.index >= OutcomeBand.competitive.index &&
      (moverAfter - moverBefore) > kBandHysteresisPp;
  return savedFromLosing || climbedFromWorse;
}

/// Engine-top conversion that keeps a real advantage when the natural
/// alternative would surrender it (band drop with a supporting MultiPV gap).
bool _isAdvantageConversion({
  required bool playedIsBest,
  required double moverBefore,
  required double moverAfter,
  required double alternativeMoverWin,
  required double alternativeGap,
}) {
  if (!playedIsBest) return false;
  if (alternativeGap < kGreatSupportingPathMinGapPp) return false;
  final beforeBand = outcomeBandFor(moverBefore);
  final afterBand = outcomeBandFor(moverAfter);
  if (beforeBand.index < OutcomeBand.better.index) return false;
  if (afterBand.index < OutcomeBand.better.index) return false;
  return outcomeBandFor(alternativeMoverWin).index < OutcomeBand.better.index;
}

// ── Brilliant (!!) high-precision path ─────────────────────────────────────

/// Max mover win% loss (pp) for a !! candidate / verified brilliant.
///
/// A Brilliant has to be the engine's move: within one percentage point of PV1.
const double kBrilliantMaxLossPp = 1;

/// Database games a move needs before it counts as theory rather than a choice
/// the player made over the board.
const int kBookMoveMinGames = 10;

/// How far into a game the opening tree is consulted at all — a runaway guard,
/// not the real stopping rule (that is [kBookProbeDryStreak]), so a pathological
/// line cannot spend a lookup per move across a 150-move game.
///
/// The old ceiling was twenty plies, tied to the gamebase materialised view.
/// That view is only the *fast* path: handed the move line, the backend keeps
/// answering far deeper — a Marshall main line still returns 22 games at ply 36
/// — and real theory routinely runs past move fifteen, so the view's depth was
/// cutting off book long before book actually ended. Sixty plies clears any
/// real book line while still bounding the work.
const int kBookProbeMaxPlies = 60;

/// Plies in a row below [kBookMoveMinGames] that end the walk.
///
/// Deliberately not a contiguity rule. A move order can leave the database for
/// a ply and transpose straight back into a main line, and that move is still
/// theory, so one quiet ply must not close the book. Six is long enough for any
/// real transposition and short enough that a middlegame costs six spare
/// lookups before the walk gives up.
const int kBookProbeDryStreak = 6;

/// Lookups in flight at once.
const int kBookProbeConcurrency = 4;

/// Ceiling on one opening lookup, and on the walk as a whole.
///
/// A cold position at the edge of the cached view is served by a table scan —
/// measured between four and six and a half seconds — so the old four-second
/// ceiling timed out exactly where theory gets interesting. The counts are
/// collected after the engine passes, which take minutes, so neither number is
/// on the report's critical path.
const Duration kBookLookupTimeout = Duration(seconds: 12);
const Duration kBookProbeBudget = Duration(seconds: 90);

/// PV moat (pp) the played move needs over the first unplayed alternative
/// before being called Best. Being PV1 is not on its own a distinction.
///
/// Tuned so accurate, contested PV1 choices earn ★ without requiring the
/// near-only-move gap reserved for Great.
const double kBestRequiredPvMoatPp = 2.5;

/// MultiPV gap (pp, mover favour) for Great via the only-reliable-move path.
/// Alternatives this far worse mean the played move is the only practical choice.
const double kGreatOnlyGoodMoveGapPp = 7.5;

/// Supporting-path floor for Great defensive-save and advantage-conversion.
/// Below the only-reliable bar so those paths need their band evidence as well.
const double kGreatSupportingPathMinGapPp = 5;

/// Mover winning chance (pp) below which ordinary captures, recaptures and
/// retreats no longer earn a positive symbol by default.
const double kPositivePraiseWinFloorPp = 25;

/// The winning-chance gain (pp) that buys a routine-looking move its symbol
/// back, at any point on the scale.
const double kRoutinePraiseMinWinGainPp = 10;

/// Human-facing Game Report floor for a retained decisive win. The report's
/// Stockfish-to-win curve maps +3.3 to about 77.1%, so 77% intentionally treats
/// +7, +4 and +3.3 as the same won outcome for negative-symbol purposes.
const double kDecisiveWinNoErrorFloorPp = 77;

/// Mover-relative losing-side ceiling, independently tuned to -2.90 pawns.
/// A move at or below -2.90 before and after receives no negative symbol,
/// including when a numeric losing evaluation becomes forced mate. Keep the
/// winning-side floor unchanged.
final double kDecisiveLossNoErrorCeilingPp = gameReportWinPercentage(
  const GameReportLine(moves: [], depth: 0, centipawns: -290),
);

/// Minimum MultiPV gap (played vs next-best, mover pp) for non-unique best.
const double kBrilliantMinAlternativeGapPp = 8;

/// Early plies treated as opening/book for !! exclusion (half-moves).
const int kBrilliantOpeningPlyLimit = 10;

/// Minimum engine continuation length for multi-ply persistence.
const int kBrilliantMinContinuationPlies = 3;

/// Cheap prefilter: worth spending a deeper MultiPV pass on this move.
bool isBrilliantCandidate({
  required int index,
  required ChessGame game,
  required List<GameReportPosition> positions,
  required List<double> winPercentages,
}) {
  if (index < 0 || index >= game.mainline.length) return false;
  if (index + 1 >= positions.length || index + 1 >= winPercentages.length) {
    return false;
  }
  final move = game.mainline[index];
  if (move.san.contains('=')) return false;
  if (isReportLikelyOpeningBookForBrilliant(index, game)) return false;

  final before = positions[index];
  final after = positions[index + 1];
  final isWhite = move.turn == ChessColor.white;
  final beforeWin = winPercentages[index];
  final afterWin = winPercentages[index + 1];
  if (isReportCompletelyDecidedForBrilliant(
    beforeWin: beforeWin,
    afterWin: afterWin,
    isWhite: isWhite,
  )) {
    return false;
  }

  final moverChange = (afterWin - beforeWin) * (isWhite ? 1 : -1);
  if (moverChange < -2) return false;

  final playedIsBest =
      before.bestLine.moves.isNotEmpty &&
      before.bestLine.moves.first == move.uci;
  if (!playedIsBest && moverChange < -kBrilliantMaxLossPp) return false;

  if (index > 0 &&
      isSimpleReportRecapture(
        positions[index - 1].fen,
        game.mainline[index - 1].uci,
        move.uci,
      )) {
    return false;
  }

  return isMeaningfulBrilliantInvestment(
    before.fen,
    move.uci,
    after.bestLine.moves,
  );
}

/// Full high-confidence !! gate used by [classifyGameReportMove].
///
/// Prefer fail-closed (false) over awarding !! on ordinary gambits.
bool verifyBrilliantMove({
  required int index,
  required ChessGame game,
  required List<GameReportPosition> positions,
  required List<double> winPercentages,
  required double moverChange,
  required bool playedIsBest,
  required double? alternativeWin,
  required double alternativeGap,
  required bool simpleRecapture,
  MovePositionFacts? facts,
  GameReportEvidencePolicy evidencePolicy = GameReportEvidencePolicy.native,
}) {
  if (index < 0 || index >= game.mainline.length) return false;
  if (index + 1 >= positions.length || index + 1 >= winPercentages.length) {
    return false;
  }
  final move = game.mainline[index];
  final before = positions[index];
  final after = positions[index + 1];
  return verifyBrilliantEvidence(
    ReportMoveEvidence(
      beforeFen: before.fen,
      uci: move.uci,
      san: move.san,
      isWhite: move.turn == ChessColor.white,
      beforeWin: winPercentages[index],
      afterWin: winPercentages[index + 1],
      moverChange: moverChange,
      playedIsBest: playedIsBest,
      lineCount: before.lines.length,
      alternativeWin: alternativeWin,
      alternativeGap: alternativeGap,
      previousUci: index > 0 ? game.mainline[index - 1].uci : null,
      simpleRecapture: simpleRecapture,
      // Neither is read by the Brilliant gate.
      positiveEvidenceVerified: true,
      judgement: null,
      likelyOpeningBook:
          () => isReportLikelyOpeningBookForBrilliant(index, game),
      previousPositionWin:
          evidencePolicy == GameReportEvidencePolicy.native && index > 0
              ? gameReportWinPercentage(positions[index - 1].bestLine)
              : null,
      continuation: after.bestLine.moves,
    ),
    facts: facts,
  );
}

/// [verifyBrilliantMove] on [ReportMoveEvidence]. A null
/// [ReportMoveEvidence.continuation] (an evaluator that gives no line, such
/// as Toby) skips the multi-ply persistence check only; a null
/// [ReportMoveEvidence.previousPositionWin] skips the already-won gate.
bool verifyBrilliantEvidence(ReportMoveEvidence e, {MovePositionFacts? facts}) {
  final isWhite = e.isWhite;
  final beforeWin = e.beforeWin;
  final afterWin = e.afterWin;
  final moverChange = e.moverChange;
  final alternativeWin = e.alternativeWin;
  final alternativeGap = e.alternativeGap;

  // A decisive reply cannot acquire !! merely by converting an advantage
  // already established before the opponent moved. The three-position
  // exception is for a newly created tactical win, not an older won game.
  final moverBefore = isWhite ? beforeWin : 100 - beforeWin;
  final moverAfter = isWhite ? afterWin : 100 - afterWin;
  final preWin = e.previousPositionWin;
  if (preWin != null &&
      moverBefore >= kBandBetterMax &&
      moverAfter >= kBandBetterMax) {
    if ((isWhite ? preWin : 100 - preWin) >=
        kBandCompetitiveMax - kBandHysteresisPp) {
      return false;
    }
  }

  // ── Hard exclusions ────────────────────────────────────────────────────
  if (e.san.contains('=')) return false;
  if (e.simpleRecapture) return false;
  // A forced reply, a recapture or an attacked piece stepping aside is never
  // Brilliant, however well the engine scores it.
  final moveFacts =
      facts ??
      describeMove(
        beforeFen: e.beforeFen,
        playedUci: e.uci,
        previousUci: e.previousUci,
      );
  if (moveFacts.isForcedOrRoutine) return false;
  if (e.likelyOpeningBook()) return false;
  if (isReportCompletelyDecidedForBrilliant(
    beforeWin: beforeWin,
    afterWin: afterWin,
    isWhite: isWhite,
  )) {
    return false;
  }
  if (alternativeWin != null &&
      _isLosingOrAlternateCrushing(
        afterWin: afterWin,
        alternativeWin: alternativeWin,
        isWhite: isWhite,
      )) {
    return false;
  }
  final losing = isWhite ? afterWin < 48 : afterWin > 52;
  if (losing) return false;

  // ── Engine-best or effectively tied ────────────────────────────────────
  final tiedForBest = moverChange >= -kBrilliantMaxLossPp;
  if (!e.playedIsBest && !tiedForBest) return false;
  if (moverChange < -kBrilliantMaxLossPp) return false;

  // Need MultiPV alternatives for prestige; single-line "only move" is not !!.
  if (e.lineCount < 2 || alternativeWin == null) return false;

  // Clear edge over ordinary alternatives, or a uniquely strong only-move.
  final onlyMoveResource = alternativeGap >= 12;
  final meaningfulGap = alternativeGap >= kBrilliantMinAlternativeGapPp;
  if (!onlyMoveResource && !meaningfulGap) return false;

  // ── Material / tactical investment ─────────────────────────────────────
  final continuation = e.continuation;
  if (!isMeaningfulBrilliantInvestment(
    e.beforeFen,
    e.uci,
    continuation ?? const <String>[],
  )) {
    return false;
  }

  // ── Multi-ply persistence (not only the immediate reply) ───────────────
  if (continuation != null &&
      !brilliantContinuationPersists(
        beforeFen: e.beforeFen,
        playedUci: e.uci,
        continuationAfterMove: continuation,
        afterWin: afterWin,
        isWhite: isWhite,
      )) {
    return false;
  }

  return true;
}

/// Opening / book exclusion for !!: early quiet development and gambit territory.
///
/// Sparse FENs (endgame studies / crafted boards) are not treated as opening
/// just because the half-move index is low.
bool isReportLikelyOpeningBookForBrilliant(int index, ChessGame game) {
  if (index >= kBrilliantOpeningPlyLimit) return false;
  final move = game.mainline[index];
  return isReportLikelyOpeningBookMove(
    ply: index,
    startFen: game.startingFen,
    beforeFen:
        () => index == 0 ? game.startingFen : game.mainline[index - 1].fen,
    san: move.san,
    uci: move.uci,
  );
}

/// [isReportLikelyOpeningBookForBrilliant] for a move given by its [ply]
/// (half-moves from [startFen]), the position it is played from, and its
/// SAN and UCI.
bool isReportLikelyOpeningBookMove({
  required int ply,
  required String startFen,
  required String Function() beforeFen,
  required String san,
  required String uci,
}) {
  if (ply >= kBrilliantOpeningPlyLimit) return false;
  if (_sidePieceCount(startFen) <= 12) return false;
  // Quiet early moves in a full opening are book-like.
  final tactical = san.contains('x') || san.contains('+') || san.contains('#');
  if (!tactical) return true;
  // Early pawn gambits (even with captures) are not prestigious !! material.
  try {
    final pos = Chess.fromSetup(Setup.parseFen(beforeFen()));
    final played = NormalMove.fromUci(uci);
    if (!pos.isLegal(played)) return true;
    final piece = pos.board.pieceAt(played.from);
    if (piece?.role == Role.pawn) return true;
  } catch (_) {
    return true;
  }
  return false;
}

int _sidePieceCount(String fen) {
  try {
    final pos = Chess.fromSetup(Setup.parseFen(fen));
    var n = 0;
    for (final sq in Square.values) {
      if (pos.board.pieceAt(sq) != null) n++;
    }
    return n;
  } catch (_) {
    return 32;
  }
}

/// Completely decided positions: !! has no prestige value.
bool isReportCompletelyDecidedForBrilliant({
  required double beforeWin,
  required double afterWin,
  required bool isWhite,
}) {
  final moverBefore = isWhite ? beforeWin : (100 - beforeWin);
  final moverAfter = isWhite ? afterWin : (100 - afterWin);
  return moverBefore >= 92 ||
      moverBefore <= 8 ||
      moverAfter >= 95 ||
      moverAfter <= 5;
}

/// Meaningful material investment for !! (not routine development / exchanges).
///
/// Accepts only real sacs:
/// - classic immediate piece sacrifice (opponent takes on destination),
///   with invested piece value ≥ 3 (no pawn-only offers);
/// - declined/delayed sac: after the move, the opponent can capture our
///   just-moved piece and a one-exchange SEE is net-negative for us
///   (truly hanging / underprotected — not a protected piece on an attacked
///   square where the trade is equal or better for us).
///
/// Quiet piece moves (e.g. Nc3) are never investments — fail closed.
bool isMeaningfulBrilliantInvestment(
  String fen,
  String playedUci,
  List<String> bestContinuation,
) {
  try {
    final position = Chess.fromSetup(Setup.parseFen(fen));
    final move = NormalMove.fromUci(playedUci);
    if (!position.isLegal(move)) return false;
    final moving = position.board.pieceAt(move.from);
    if (moving == null || moving.role == Role.king) return false;
    final captured = position.board.pieceAt(move.to);
    final invested = _pieceValue(moving.role);
    final immediateGain = captured == null ? 0 : _pieceValue(captured.role);
    // Equal or winning capture is not a sacrifice.
    if (immediateGain >= invested) return false;
    // Pawn-only offers are not !! investment (opening gambits, etc.).
    if (invested < 3) return false;

    final after = position.play(move);
    // Accepted in PV *or* declined: require one-exchange SEE net-negative for
    // us on the destination (true hang / underprotection). Protected pieces
    // taken into a fair recapture (e.g. N on c3 hit by pawn, defended by pawn)
    // do not count as !! material investment.
    //
    // This SEE gate is what enforces "acceptance creates a real material
    // deficit": it requires the mover to end at least a full minor down. That
    // is one step stricter than counting a bare exchange sacrifice, chosen
    // deliberately to favour precision — a missed !! costs less than a wrong
    // one.
    return _isNetHangingPiece(after, square: move.to, owner: moving.color);
  } catch (_) {
    return false;
  }
}

/// One-exchange SEE: opponent takes our piece on [square]; we recapture with
/// the cheapest defender if any. Net < 0 for [owner] ⇒ truly hanging /
/// underprotected (protected equal trades return false).
bool _isNetHangingPiece(
  Position position, {
  required Square square,
  required Side owner,
}) => isNetHangingPiece(position, square: square, owner: owner);

/// Multi-ply persistence: the idea survives several continuation plies.
///
/// Immediate-reply capture alone is not enough — require either:
/// - a long enough PV (≥ [kBrilliantMinContinuationPlies]),
/// - material recovery / continued pressure along that PV, or
/// - a short mate sequence.
bool brilliantContinuationPersists({
  required String beforeFen,
  required String playedUci,
  required List<String> continuationAfterMove,
  required double afterWin,
  required bool isWhite,
  int minPlies = kBrilliantMinContinuationPlies,
}) {
  final moverAfter = isWhite ? afterWin : (100 - afterWin);
  // Position must not collapse for the sacrificer after the move.
  if (moverAfter < 48) return false;

  try {
    Position position = Chess.fromSetup(Setup.parseFen(beforeFen));
    final move = NormalMove.fromUci(playedUci);
    if (!position.isLegal(move)) return false;
    position = position.play(move);

    // Immediate mate after the sac is rare but valid multi-ply "persistence".
    if (position.isCheckmate) return true;

    if (continuationAfterMove.length < minPlies) {
      // Short PV only acceptable if it ends in mate for the sacrificer.
      return _continuationEndsInMateFor(
        position,
        continuationAfterMove,
        side: isWhite ? Side.white : Side.black,
      );
    }

    final materialAfterMove = _materialBalanceWhite(position);
    final sacrificer = isWhite ? Side.white : Side.black;
    // Do NOT count the check from the played move itself as multi-ply
    // persistence — that would mark any checking best-move with a long PV.
    var sawContinuationCheck = false;
    var sacAcceptedInPv = false;
    var materialAfterAcceptance = materialAfterMove;
    var pos = position;
    final dest = move.to;
    final plies = math.min(minPlies, continuationAfterMove.length);
    for (var i = 0; i < plies; i++) {
      final step = NormalMove.fromUci(continuationAfterMove[i]);
      if (!pos.isLegal(step)) return false;
      // First reply captures our sacrificed unit on its destination.
      if (i == 0 && step.to == dest) {
        final victim = pos.board.pieceAt(dest);
        if (victim != null && victim.color == sacrificer) {
          sacAcceptedInPv = true;
        }
      }
      pos = pos.play(step);
      if (i == 0 && sacAcceptedInPv) {
        materialAfterAcceptance = _materialBalanceWhite(pos);
      }
      // Checks only count after the opponent has answered (ply index >= 1).
      if (i >= 1 && pos.isCheck) sawContinuationCheck = true;
      if (pos.isCheckmate) {
        final matingSide = pos.turn == Side.white ? Side.black : Side.white;
        return matingSide == sacrificer;
      }
    }

    final materialLater = _materialBalanceWhite(pos);
    final recoveryDelta =
        isWhite
            ? (materialLater - materialAfterAcceptance)
            : (materialAfterAcceptance - materialLater);
    // Persistence: continued attack after the reply, or material recovery
    // *after the sac was accepted in the PV* — not a quiet PV that never
    // touches the offered piece (materialDelta == 0 for free).
    if (sawContinuationCheck) return true;
    if (sacAcceptedInPv && recoveryDelta >= 0) return true;
    return false;
  } catch (_) {
    return false;
  }
}

bool _continuationEndsInMateFor(
  Position start,
  List<String> ucis, {
  required Side side,
}) {
  try {
    var pos = start;
    for (final uci in ucis) {
      final step = NormalMove.fromUci(uci);
      if (!pos.isLegal(step)) return false;
      pos = pos.play(step);
    }
    if (!pos.isCheckmate) return false;
    final matingSide = pos.turn == Side.white ? Side.black : Side.white;
    return matingSide == side;
  } catch (_) {
    return false;
  }
}

int _materialBalanceWhite(Position position) =>
    reportMaterialBalanceWhite(position);

bool isReportPieceSacrifice(
  String fen,
  String playedUci,
  List<String> bestContinuation,
) {
  try {
    final position = Chess.fromSetup(Setup.parseFen(fen));
    final move = NormalMove.fromUci(playedUci);
    if (!position.isLegal(move)) return false;
    final moving = position.board.pieceAt(move.from);
    if (moving == null || moving.role == Role.king) return false;
    final captured = position.board.pieceAt(move.to);
    final invested = _pieceValue(moving.role);
    final immediateGain = captured == null ? 0 : _pieceValue(captured.role);
    if (immediateGain >= invested || bestContinuation.isEmpty) return false;
    final reply = NormalMove.fromUci(bestContinuation.first);
    final after = position.play(move);
    if (!after.isLegal(reply)) return false;
    final replyCapture = after.board.pieceAt(reply.to);
    return reply.to == move.to &&
        replyCapture != null &&
        _pieceValue(replyCapture.role) >= invested;
  } catch (_) {
    return false;
  }
}

bool isSimpleReportRecapture(
  String fen,
  String previousUci,
  String currentUci,
) {
  try {
    final position = Chess.fromSetup(Setup.parseFen(fen));
    final previous = NormalMove.fromUci(previousUci);
    final current = NormalMove.fromUci(currentUci);
    if (!position.isLegal(previous)) return false;
    if (position.board.pieceAt(previous.to) == null) return false;
    final after = position.play(previous);
    return after.isLegal(current) &&
        current.to == previous.to &&
        after.board.pieceAt(current.to) != null;
  } catch (_) {
    return false;
  }
}

int _pieceValue(Role role) => reportPieceValue(role);

({double white, double black}) computeGameReportAccuracy(
  List<double> winPercentages,
) {
  if (winPercentages.length < 2) return (white: 0, black: 0);
  final moveAccuracies = <double>[];
  for (var i = 1; i < winPercentages.length; i++) {
    final loss =
        i.isOdd
            ? math.max(0.0, winPercentages[i - 1] - winPercentages[i])
            : math.max(0.0, winPercentages[i] - winPercentages[i - 1]);
    final raw =
        103.1668100711649 * math.exp(-0.04354415386753951 * loss) -
        3.166924740191411;
    moveAccuracies.add((raw + 1).clamp(0, 100).toDouble());
  }
  final weights = _accuracyWeights(winPercentages);
  return (
    white: _playerAccuracy(moveAccuracies, weights, even: true),
    black: _playerAccuracy(moveAccuracies, weights, even: false),
  );
}

List<double> _accuracyWeights(List<double> values) {
  final windowSize = (values.length / 10).ceil().clamp(2, 8);
  final half = (windowSize / 2).round();
  return [
    for (var i = 1; i < values.length; i++)
      _standardDeviation(
        i - half < 0
            ? values.take(windowSize).toList()
            : i + half > values.length
            ? values.skip(math.max(0, values.length - windowSize)).toList()
            : values.sublist(i - half, i + half),
      ).clamp(0.5, 12).toDouble(),
  ];
}

double _standardDeviation(List<double> values) {
  if (values.isEmpty) return 0.5;
  final mean = values.reduce((a, b) => a + b) / values.length;
  final variance =
      values.map((value) => math.pow(value - mean, 2)).reduce((a, b) => a + b) /
      values.length;
  return math.sqrt(variance);
}

double _playerAccuracy(
  List<double> accuracies,
  List<double> weights, {
  required bool even,
}) {
  final selected = <double>[];
  final selectedWeights = <double>[];
  for (var i = 0; i < accuracies.length; i++) {
    if (i.isEven == even) {
      selected.add(accuracies[i]);
      selectedWeights.add(weights[i]);
    }
  }
  if (selected.isEmpty) return 0;
  final weightSum = selectedWeights.reduce((a, b) => a + b);
  final weighted =
      [
        for (var i = 0; i < selected.length; i++)
          selected[i] * selectedWeights[i],
      ].reduce((a, b) => a + b) /
      weightSum;
  final harmonic =
      selected.length /
      selected.map((value) => 1 / math.max(value, 10)).reduce((a, b) => a + b);
  return (weighted + harmonic) / 2;
}

({int white, int black})? computeGameReportEstimatedRatings(
  List<GameReportPosition> positions, {
  int? whiteRating,
  int? blackRating,
}) {
  if (positions.length < 3) return null;
  var whiteLoss = 0.0;
  var blackLoss = 0.0;
  var whiteMoves = 0;
  var blackMoves = 0;
  var previous = _boundedCp(positions.first.bestLine);
  for (var i = 1; i < positions.length; i++) {
    final cp = _boundedCp(positions[i].bestLine);
    if (i.isOdd) {
      whiteLoss += math.max(0, previous - cp);
      whiteMoves++;
    } else {
      blackLoss += math.max(0, cp - previous);
      blackMoves++;
    }
    previous = cp;
  }
  if (whiteMoves == 0 || blackMoves == 0) return null;
  return (
    white: _ratingFromCpl(whiteLoss / whiteMoves, whiteRating ?? blackRating),
    black: _ratingFromCpl(blackLoss / blackMoves, blackRating ?? whiteRating),
  );
}

double _boundedCp(GameReportLine line) {
  final mate = line.mate;
  if (mate != null) return mate > 0 ? 1000 : -1000;
  return (line.centipawns ?? 0).clamp(-1000, 1000).toDouble();
}

int _ratingFromCpl(double cpl, int? knownRating) {
  final fromCpl = 3100 * math.exp(-0.01 * cpl);
  if (knownRating == null || knownRating <= 0) return fromCpl.round();
  final expected = -100 * math.log(math.min(knownRating, 3100) / 3100);
  final difference = cpl - expected;
  final adjusted =
      difference > 0
          ? knownRating * math.exp(-0.005 * difference)
          : knownRating / math.exp(0.005 * difference);
  return adjusted.clamp(100, 3500).round();
}
