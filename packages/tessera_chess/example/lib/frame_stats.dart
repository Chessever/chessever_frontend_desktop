import 'dart:async';
import 'dart:collection';
import 'dart:convert';
import 'dart:math' as math;
import 'dart:ui' show FramePhase, FrameTiming;

import 'package:flutter/foundation.dart';
import 'package:flutter/scheduler.dart';

/// Rolling frame statistics from two clocks.
///
/// Requested frames come from vsync timestamps on the UI thread. Drawn frames
/// come from FrameTiming's raster-finish times: on the web (skwasm) and on
/// desktop the raster runs on its own thread, so the UI thread can keep
/// asking for 120 frames a second while the GPU work finishes only 60 of
/// them. Drawn frames per second is what the screen shows.
class FrameStats extends ChangeNotifier {
  FrameStats() {
    SchedulerBinding.instance.addTimingsCallback(_onTimings);
    SchedulerBinding.instance.addPersistentFrameCallback(_onFrame);
    // Flip to idle once frames stop; notifying only on the flip keeps the
    // readout from drawing frames of its own while nothing moves.
    _idleTimer = Timer.periodic(const Duration(milliseconds: 500), (_) {
      final idle =
          DateTime.now().difference(_lastFrameWall).inMilliseconds > 1000;
      if (idle != _idle) {
        _idle = idle;
        notifyListeners();
      }
    });
  }

  final ListQueue<double> _intervals = ListQueue(); // ms between frames
  final ListQueue<double> _build = ListQueue();
  final ListQueue<double> _raster = ListQueue();
  final ListQueue<double> _drawn = ListQueue(); // ms between finished frames
  // What a frame costs, whatever the frame rate: the slower of its UI-thread
  // and raster work (the two run in parallel, one frame apart), and the time
  // from its vsync until it was on screen.
  final ListQueue<double> _cost = ListQueue();
  final ListQueue<double> _span = ListQueue();
  int? _lastRasterEnd;
  Duration? _lastFrame;
  DateTime _lastFrameWall = DateTime.now();
  late final Timer _idleTimer;
  bool _idle = true;
  int _frames = 0;
  DateTime _lastNotify = DateTime.now();
  String label = '';

  static const int _window = 240;

  /// True when no frame has been drawn for a second.
  bool get idle => _idle || _intervals.isEmpty;

  @override
  void dispose() {
    _idleTimer.cancel();
    super.dispose();
  }

  void _onFrame(Duration timeStamp) {
    final last = _lastFrame;
    _lastFrame = timeStamp;
    if (last == null) return;
    final ms = (timeStamp - last).inMicroseconds / 1000;
    // A gap over 250 ms is idle time, not a slow frame. A lone frame after
    // such a gap (like the one the readout itself causes when it flips to
    // "idle") is not activity either; only back-to-back frames are.
    if (ms <= 0 || ms > 250) return;
    _lastFrameWall = DateTime.now();
    _idle = false;
    _push(_intervals, ms);
    _frames++;
    final now = DateTime.now();
    if (now.difference(_lastNotify).inMilliseconds > 500) {
      _lastNotify = now;
      notifyListeners();
    }
  }

  void _onTimings(List<FrameTiming> timings) {
    // The engine reports timings in batches; the first batch after a reset
    // still describes frames from before it (the other renderer).
    if (_skipTimingBatch) {
      _skipTimingBatch = false;
      return;
    }
    for (final t in timings) {
      final build = t.buildDuration.inMicroseconds / 1000;
      final raster = t.rasterDuration.inMicroseconds / 1000;
      _push(_build, build);
      _push(_raster, raster);
      _push(_cost, math.max(build, raster));
      final vsync = t.timestampInMicroseconds(FramePhase.vsyncStart);
      final finish = t.timestampInMicroseconds(FramePhase.rasterFinish);
      if (finish > vsync) _push(_span, (finish - vsync) / 1000);
      final end = t.timestampInMicroseconds(FramePhase.rasterFinish);
      final last = _lastRasterEnd;
      _lastRasterEnd = end;
      if (last == null) continue;
      final ms = (end - last) / 1000;
      // As with requested frames, a long gap is idle time, not a slow frame.
      if (ms > 0 && ms <= 250) _push(_drawn, ms);
    }
  }

  void _push(ListQueue<double> q, double v) {
    q.addLast(v);
    if (q.length > _window) q.removeFirst();
  }

  bool _skipTimingBatch = false;

  void reset() {
    _intervals.clear();
    _build.clear();
    _raster.clear();
    _drawn.clear();
    _cost.clear();
    _span.clear();
    _lastRasterEnd = null;
    _lastFrame = null;
    _frames = 0;
    _skipTimingBatch = true;
    notifyListeners();
  }

  static double _pct(Iterable<double> values, double p) {
    if (values.isEmpty) return 0;
    final sorted = values.toList()..sort();
    return sorted[math.min(sorted.length - 1, (sorted.length * p).floor())];
  }

  static double _rate(ListQueue<double> intervals) {
    if (intervals.isEmpty) return 0;
    final mean = intervals.reduce((a, b) => a + b) / intervals.length;
    return 1000 / mean;
  }

  /// Frames the UI thread started per second.
  double get fps => _rate(_intervals);

  /// Frames the raster finished per second: what reaches the screen.
  double get drawnFps => _rate(_drawn);

  double get frameP50 => _pct(_intervals, 0.5);
  double get frameP95 => _pct(_intervals, 0.95);
  double get buildP50 => _pct(_build, 0.5);
  double get buildP95 => _pct(_build, 0.95);
  double get rasterP50 => _pct(_raster, 0.5);
  double get rasterP95 => _pct(_raster, 0.95);
  int get frames => _frames;

  double get costP50 => _pct(_cost, 0.5);
  double get costP99 => _pct(_cost, 0.99);
  double get costMax => _cost.isEmpty ? 0 : _cost.reduce(math.max);
  double get spanP99 => _pct(_span, 0.99);
  double get spanMax => _span.isEmpty ? 0 : _span.reduce(math.max);

  /// Frames a second this page could draw if every frame cost what its
  /// 99th-percentile frame did. On a page that moves in bursts (a game being
  /// played) this, not the drawn rate, says whether frames keep up: the
  /// pauses between moves would read as slow frames in an average.
  double get capacityFps => costP99 <= 0 ? 0 : 1000 / costP99;

  /// Frames in the window that reached the screen later than [budgetMs]
  /// after their vsync.
  int late(double budgetMs) => _span.where((v) => v > budgetMs).length;

  /// One machine-readable line for a headless run of an interactive page.
  void reportPlay(String label) {
    if (_cost.length < 30) return;
    String f(double v) => v.toStringAsFixed(2);
    // ignore: avoid_print
    print(
      'TESSERA_PLAY ${jsonEncode({'label': label, 'frames': _cost.length, 'costP50': f(costP50), 'costP99': f(costP99), 'costMax': f(costMax), 'buildP99': f(_pct(_build, 0.99)), 'buildMax': f(_build.reduce(math.max)), 'rasterP99': f(_pct(_raster, 0.99)), 'rasterMax': f(_raster.reduce(math.max)), 'spanP99': f(spanP99), 'spanMax': f(spanMax), 'late8': late(8.34), 'late16': late(16.7), 'capacityFps': capacityFps.toStringAsFixed(0), 'oldDrawnFps': drawnFps.toStringAsFixed(0)})}',
    );
  }

  /// One machine-readable line for headless benchmark runs.
  void report() {
    if (_intervals.length < 30) return;
    // ignore: avoid_print
    print(
      'TESSERA_STATS ${jsonEncode({'label': label, 'frames': _frames, 'fps': fps.toStringAsFixed(1), 'drawnFps': drawnFps.toStringAsFixed(1), 'frameP50': frameP50.toStringAsFixed(2), 'frameP95': frameP95.toStringAsFixed(2), 'buildP50': buildP50.toStringAsFixed(2), 'buildP95': buildP95.toStringAsFixed(2), 'rasterP50': rasterP50.toStringAsFixed(2), 'rasterP95': rasterP95.toStringAsFixed(2), 'web': kIsWeb})}',
    );
  }
}
