/// How fast a game report's progress bar moves while the server works.
///
/// The server says little while it analyses, so the bar follows the time a
/// report is expected to take: a quick start, a steady pace up to
/// [_atExpected], then ever slower without stopping. Every number that has to
/// change when reports get faster is in this file.
///
/// Same numbers as the phone app's
/// `lib/screens/chessboard/game_review/game_report_progress.dart`
/// (`chessever-frontend`): change both together. Pure Dart.
library;

import 'dart:math' as math;

/// Expected seconds: a fixed part plus a part per full move. Measured on
/// 2026-12-24 for about 50 moves: 5.4 s on a fast server machine, 20.1 s on a
/// slow one.
const double _baseSeconds = 3;
const double _secondsPerMove = 0.2;
const double _shortestSeconds = 5;
const double _longestSeconds = 25;

/// A game that already carries its evaluations took about 3 s.
const double _evaluatedSeconds = 4;
const double _evaluatedShare = 0.9;

/// The quick start, so that a tap visibly starts something.
const double _startSeconds = 0.6;
const double _atStart = 0.10;

/// Where the bar stands at the expected time, and the end it creeps towards
/// after that without reaching it.
const double _atExpected = 0.87;
const double _ceiling = 0.97;

/// The highest value a server fraction can push the bar to.
const double _serverCeiling = 0.96;

/// How long the bar takes to fill once the report is here. The report is held
/// back this long and no longer.
const Duration kReportFinishFill = Duration(milliseconds: 250);

/// How long the server is expected to take for a game of [plies] half-moves,
/// [evaluatedPlies] of which already carry an evaluation.
double reportExpectedSeconds({required int plies, int evaluatedPlies = 0}) {
  if (plies > 0 && evaluatedPlies >= plies * _evaluatedShare) {
    return _evaluatedSeconds;
  }
  final moves = (plies + 1) ~/ 2;
  return (_baseSeconds + _secondsPerMove * moves).clamp(
    _shortestSeconds,
    _longestSeconds,
  );
}

/// The bar once this device's engine takes over from the server with the bar
/// at [shown]: it goes on from there instead of starting again.
double reportProgressAfterHandover(double shown, double localFraction) =>
    shown + (1 - shown) * localFraction.clamp(0.0, 1.0);

/// The bar of one server report. Times are seconds since it was requested.
class ReportProgressPace {
  ReportProgressPace({required double expectedSeconds})
    : _expected = math.max(expectedSeconds, _startSeconds * 2);

  final double _expected;

  /// How far the server's own fractions have moved the clock ahead.
  double _lead = 0;
  double _shown = 0;

  /// The bar's value now, from 0 to below [_ceiling]. Never goes down.
  double at(double seconds) =>
      _shown = math.max(_shown, _curve(math.max(0, seconds) + _lead));

  /// Takes a real [fraction] from the server. It only ever moves the bar
  /// forward, and the bar keeps its pace from there.
  void serverFraction(double fraction, double seconds) {
    if (!fraction.isFinite) return;
    final target = math.min(fraction, _serverCeiling);
    if (target > at(seconds)) _lead = _timeAt(target) - math.max(0, seconds);
  }

  double _curve(double t) {
    if (t <= _startSeconds) return _atStart * t / _startSeconds;
    if (t <= _expected) {
      return _atStart +
          (_atExpected - _atStart) *
              (t - _startSeconds) /
              (_expected - _startSeconds);
    }
    final over = t - _expected;
    return _atExpected +
        (_ceiling - _atExpected) * over / (over + _expected / 2);
  }

  /// The time at which [_curve] reaches [value].
  double _timeAt(double value) {
    if (value <= _atStart) return _startSeconds * value / _atStart;
    if (value <= _atExpected) {
      return _startSeconds +
          (_expected - _startSeconds) *
              (value - _atStart) /
              (_atExpected - _atStart);
    }
    final share = (value - _atExpected) / (_ceiling - _atExpected);
    return _expected + share * _expected / 2 / (1 - share);
  }
}
