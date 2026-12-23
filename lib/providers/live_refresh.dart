import 'dart:async';
import 'dart:math';

import 'package:chessever/providers/live_stream_lifecycle_provider.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';

final Random _random = Random();

/// A repeated read that has not answered by now counts as failed. Without
/// it, one request lost in a network change would block every later one.
const Duration kLiveReadTimeout = Duration(seconds: 20);

/// Wait before trying a failed read again: longer after each failure, and
/// randomised so that open tabs do not all come back at the same moment.
Duration liveRetryDelay(int attempt, {Random? random}) {
  const seconds = <int>[2, 5, 15, 30, 60, 120];
  final step = seconds[attempt.clamp(0, seconds.length - 1)];
  final spread = 0.75 + (random ?? _random).nextDouble() * 0.5;
  return Duration(milliseconds: (step * 1000 * spread).round());
}

/// Whether a repeated read may run again after failures.
///
/// Uses the wall clock, so time spent asleep counts as waited.
class LiveRetryGate {
  int _failures = 0;
  DateTime? _until;

  bool get failing => _failures > 0;

  bool isOpen(DateTime now) {
    final until = _until;
    return until == null || !now.isBefore(until);
  }

  void failed(DateTime now) => _until = now.add(liveRetryDelay(_failures++));

  void reset() {
    _failures = 0;
    _until = null;
  }
}

/// Re-runs a polling provider after [every], and not while the app is hidden:
/// a poll that came due meanwhile runs on return.
class LivePoll {
  LivePoll(this._ref, {required Duration every}) {
    _ref.listen<bool>(liveGameStreamingLifecycleProvider, (_, visible) {
      if (visible && _due) _run();
    });
    _ref.onDispose(() {
      _disposed = true;
      _timer?.cancel();
    });
    _arm(every);
  }

  final Ref _ref;
  Timer? _timer;
  bool _due = false;
  bool _disposed = false;

  void _run() {
    if (!_disposed) _ref.invalidateSelf();
  }

  void _arm(Duration wait) {
    if (_disposed) return;
    _timer?.cancel();
    _timer = Timer(wait, () {
      _due = true;
      if (_ref.read(liveGameStreamingLifecycleProvider)) _run();
    });
  }

  /// The read failed for the [failures]th time in a row: wait longer.
  void failed(int failures, {required Duration every}) {
    final steps = failures.clamp(1, 3);
    _arm(every * (1 << steps) * (0.75 + _random.nextDouble() * 0.5));
  }
}

/// Goes up each time a live stream works again after it had failed: the
/// network is back, or the backend is. Reads that failed meanwhile need not
/// sit out the rest of their wait.
final liveRecoveryProvider = StateProvider<int>((ref) => 0);

/// Keeps a Supabase table stream alive for as long as its provider is.
///
/// `SupabaseStreamBuilder` closes for good when one of its reads fails, which
/// includes the read it does after a reconnect, and a channel whose join was
/// refused (an expired sign-in) is never joined again. A provider holding
/// such a stream then keeps its last value for the rest of the session. This
/// opens a new stream after any end or error, waiting longer each time.
///
/// While the app is hidden nothing is subscribed; on return a new stream
/// reads the current rows. The provider keeps its last value in between.
Stream<T> keepLiveStream<T>(Ref ref, Stream<T> Function() open) {
  final controller = StreamController<T>();
  StreamSubscription<T>? source;
  Timer? retry;
  var generation = 0;
  var attempt = 0;
  var hasValue = false;
  var failed = false;
  var disposed = false;
  var visible = ref.read(liveGameStreamingLifecycleProvider);

  void stop() {
    generation++;
    retry?.cancel();
    retry = null;
    unawaited(source?.cancel());
    source = null;
  }

  late void Function() start;

  void restartLater(DateTime openedAt) {
    stop();
    // Every stream begins with a read, so one value does not mean it is
    // healthy; staying open for a while does.
    if (DateTime.now().difference(openedAt) > const Duration(seconds: 30)) {
      attempt = 0;
    }
    failed = true;
    retry = Timer(liveRetryDelay(attempt++), start);
  }

  start = () {
    stop();
    if (disposed || !visible) return;
    final mine = generation;
    final openedAt = DateTime.now();
    bool current() => !disposed && mine == generation;
    source = open().listen(
      (value) {
        if (!current()) return;
        hasValue = true;
        controller.add(value);
        if (failed) {
          failed = false;
          ref.read(liveRecoveryProvider.notifier).state++;
        }
      },
      onError: (Object error, StackTrace stackTrace) {
        if (!current()) return;
        // Listeners keep the last good value; only a stream that never had
        // one reports that it cannot be read.
        if (!hasValue) controller.addError(error, stackTrace);
        restartLater(openedAt);
      },
      onDone: () {
        if (current()) restartLater(openedAt);
      },
    );
  };

  ref.listen<bool>(liveGameStreamingLifecycleProvider, (_, next) {
    if (next == visible) return;
    visible = next;
    attempt = 0;
    visible ? start() : stop();
  });
  ref.onDispose(() {
    disposed = true;
    stop();
    unawaited(controller.close());
  });
  start();
  return controller.stream;
}
