/// The evaluation curve shown while a game report is being prepared.
///
/// A report takes seconds to minutes. Within about a second this device can
/// draw a rough curve: from the `[%eval]` comments the game already carries, or
/// from a short, shallow search. It is a picture to look at while waiting,
/// never a report: [GameReportPreview] has no field for a move label, an
/// accuracy or a rating, and nothing here is saved, cached or sent.
library;

import 'dart:async';

import 'package:flutter/foundation.dart';

import 'package:chessever/desktop/services/engine/game_analysis_report.dart';
import 'package:chessever/desktop/services/engine/game_report_from_pgn.dart';
import 'package:chessever/desktop/services/engine/uci_engine.dart';
import 'package:chessever/screens/chessboard/analysis/chess_game.dart';
import 'package:chessever/web/report_preview_host.dart';
import 'package:chessever/web/web_engine_process_stub.dart'
    if (dart.library.js_interop) 'package:chessever/web/web_engine_process.dart';

/// Build-time off switch, for the desktop apps. The website is switched off
/// without a build: `docs/agents/web.md`.
const bool kGameReportPreviewEnabled = bool.fromEnvironment(
  'GAME_REPORT_PREVIEW',
  defaultValue: true,
);

const int kGameReportPreviewDepth = 8;

/// The longest the preview search may run on the user's device.
const Duration kGameReportPreviewBudget = Duration(seconds: 1);

/// Share of the played moves that need an `[%eval]` before the curve is drawn
/// from the PGN alone.
const double _kMinPgnCoverage = 0.9;

@immutable
class GameReportPreview {
  const GameReportPreview({
    required this.fingerprint,
    required this.winPercentages,
  });

  /// The [gameReportFingerprint] of the game this curve belongs to.
  final String fingerprint;

  /// White's win percentage for the start position and after every move.
  final List<double> winPercentages;
}

@immutable
class GameReportPreviewState {
  const GameReportPreviewState({this.preview, this.pending = false});

  final GameReportPreview? preview;

  /// A curve is being computed and is expected within about a second.
  final bool pending;
}

/// The curve the game's own `[%eval]` comments describe, or null when they do
/// not cover (nearly) the whole game.
GameReportPreview? gameReportPreviewFromPgn(ChessGame game) {
  final mainline = game.mainline;
  if (mainline.isEmpty) return null;
  final known = <double?>[
    // A PGN never holds the start position's evaluation.
    null,
    for (final move in mainline)
      if (parseSavedReportEvaluation(move.eval) case final line?)
        gameReportWinPercentage(line)
      else
        null,
  ];
  final evaluated = known.whereType<double>().length;
  if (evaluated == 0) return null;
  // Lichess leaves the final mate or stalemate without an evaluation.
  known.last ??= _terminalWinPercentage(mainline.last.fen);
  if (known.whereType<double>().length < mainline.length * _kMinPgnCoverage) {
    return null;
  }
  return _previewFrom(game, known);
}

double? _terminalWinPercentage(String fen) {
  final terminal = terminalGameReportPosition(fen);
  return terminal == null ? null : gameReportWinPercentage(terminal.bestLine);
}

GameReportPreview? _previewFrom(ChessGame game, List<double?> known) {
  final curve = _withoutGaps(known);
  if (curve == null) return null;
  return GameReportPreview(
    fingerprint: gameReportFingerprint(game),
    winPercentages: List.unmodifiable(curve),
  );
}

/// Draws a straight line over positions nobody evaluated.
List<double>? _withoutGaps(List<double?> known) {
  final first = known.indexWhere((value) => value != null);
  if (first < 0) return null;
  final curve = List<double>.filled(known.length, known[first]!);
  var previous = first;
  for (var i = first + 1; i < known.length; i++) {
    final value = known[i];
    if (value == null) {
      curve[i] = curve[previous];
      continue;
    }
    final from = curve[previous];
    for (var j = previous + 1; j <= i; j++) {
      curve[j] = from + (value - from) * (j - previous) / (i - previous);
    }
    previous = i;
  }
  return curve;
}

/// The order positions are searched in: every fourth one and the last, then
/// the ones between. A slow device that runs out of time still has a curve
/// over the whole game. [coarse] is how many come first.
({List<int> order, int coarse}) gameReportPreviewOrder(int positions) {
  final coarse = [
    for (var i = 0; i < positions; i += 4) i,
    if (positions > 1 && (positions - 1) % 4 != 0) positions - 1,
  ];
  final taken = coarse.toSet();
  return (
    order: [
      ...coarse,
      for (var i = 2; i < positions; i += 4)
        if (!taken.contains(i)) i,
      for (var i = 1; i < positions; i += 2)
        if (!taken.contains(i)) i,
    ],
    coarse: coarse.length,
  );
}

/// White's win percentage from a UCI `info … score …` line about [fen].
double? previewWinPercentageFromUci(String info, String fen) {
  final match = _uciScore.firstMatch(info);
  if (match == null) return null;
  final value = int.parse(match.group(2)!);
  final sign = fen.split(' ').elementAtOrNull(1) == 'b' ? -1 : 1;
  return gameReportWinPercentage(
    match.group(1) == 'mate'
        ? GameReportLine(moves: const [], depth: 0, mate: sign * value)
        : GameReportLine(moves: const [], depth: 0, centipawns: sign * value),
  );
}

final _uciScore = RegExp(r' score (cp|mate) (-?\d+)');

/// Starts the engine a preview may use, or answers null when there is none.
typedef GameReportPreviewEngineStarter = Future<UciEngine?> Function();

Future<UciEngine?> _startPreviewEngine() async {
  final path = kIsWeb ? kWebStockfishEnginePath : await findStockfishBinary();
  if (path == null) return null;
  final engine = await UciEngine.spawn(path);
  engine.yieldsToUser = true;
  return engine;
}

/// Owns one board tab's report preview.
class GameReportPreviewController
    extends ValueNotifier<GameReportPreviewState> {
  GameReportPreviewController({
    GameReportPreviewEngineStarter? startEngine,
    bool Function()? engineAllowed,
    Future<bool> Function()? switchedOff,
    this.budget = kGameReportPreviewBudget,
  }) : _startEngine = startEngine ?? _startPreviewEngine,
       _engineAllowed = engineAllowed ?? reportPreviewEngineAllowed,
       _switchedOff = switchedOff ?? reportPreviewSwitchedOff,
       super(const GameReportPreviewState());

  final GameReportPreviewEngineStarter _startEngine;
  final bool Function() _engineAllowed;
  final Future<bool> Function() _switchedOff;
  final Duration budget;

  int _run = 0;
  UciEngine? _engine;
  bool _disposed = false;

  /// Prepares [game]'s curve. A curve already on screen for the same game
  /// stays, so a retry does not compute it twice.
  Future<void> start(ChessGame game) async {
    if (!kGameReportPreviewEnabled || _disposed || game.mainline.isEmpty) {
      return;
    }
    if (value.preview?.fingerprint == gameReportFingerprint(game)) return;
    stop();
    final run = _run;
    final fromPgn = gameReportPreviewFromPgn(game);
    if (fromPgn == null && !_engineAllowed()) {
      value = const GameReportPreviewState();
      return;
    }
    value = const GameReportPreviewState(pending: true);
    // Side by side: the switch is one small request, and waiting for it first
    // would be felt.
    final search = fromPgn == null ? _search(game, run) : null;
    final off = await _switchedOff();
    if (run != _run) return;
    if (off) {
      clear();
      return;
    }
    final preview = fromPgn ?? await search;
    if (run != _run) return;
    value = GameReportPreviewState(preview: preview);
  }

  /// Ends any running search. A finished curve stays.
  void stop() {
    _run++;
    final engine = _engine;
    _engine = null;
    if (engine != null) unawaited(engine.dispose());
    if (value.pending && !_disposed) value = const GameReportPreviewState();
  }

  /// [stop], and forgets the curve.
  void clear() {
    stop();
    if (value.preview != null) value = const GameReportPreviewState();
  }

  @override
  void dispose() {
    _disposed = true;
    stop();
    super.dispose();
  }

  Future<GameReportPreview?> _search(ChessGame game, int run) async {
    UciEngine? engine;
    try {
      engine = await _startEngine();
      if (engine == null || run != _run) return null;
      _engine = engine;
      if (!await engine.initialize(threads: 1, hashMb: 16, multiPv: 1)) {
        return null;
      }
      final fens = gameReportFens(game);
      final known = List<double?>.filled(fens.length, null);
      known.last = _terminalWinPercentage(fens.last);
      final (:order, :coarse) = gameReportPreviewOrder(fens.length);
      final clock = Stopwatch()..start();
      for (final (step, index) in order.indexed) {
        if (run != _run) return null;
        final left = budget - clock.elapsed;
        // Never beside an engine the user is playing against or running.
        if (left <= Duration.zero || UciEngine.hasUserSearch) {
          if (step < coarse) return null;
          break;
        }
        known[index] ??= await _evaluate(engine, fens[index], left);
        if (known[index] == null && step < coarse) return null;
      }
      return run == _run ? _previewFrom(game, known) : null;
    } catch (error) {
      debugPrint('[GameReport] no preview: ${error.runtimeType}');
      return null;
    } finally {
      if (identical(_engine, engine)) _engine = null;
      if (engine != null) unawaited(engine.dispose());
    }
  }

  static Future<double?> _evaluate(
    UciEngine engine,
    String fen,
    Duration limit,
  ) async {
    final done = Completer<double?>();
    String? info;
    final lines = engine.lines.listen(
      (line) {
        if (line.startsWith('bestmove')) {
          if (done.isCompleted) return;
          final last = info;
          done.complete(
            last == null ? null : previewWinPercentageFromUci(last, fen),
          );
        } else if (line.contains(' score ')) {
          info = line;
        }
      },
      onDone: () {
        if (!done.isCompleted) done.complete(null);
      },
    );
    engine
      ..send('position fen $fen')
      ..send('go depth $kGameReportPreviewDepth');
    try {
      return await done.future.timeout(limit, onTimeout: () => null);
    } finally {
      unawaited(lines.cancel());
    }
  }
}
