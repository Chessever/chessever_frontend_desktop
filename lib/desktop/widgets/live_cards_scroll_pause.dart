import 'dart:async';

import 'package:flutter/widgets.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';

import 'package:chessever/screens/chessboard/provider/current_eval_provider.dart'
    show gameCardEvalScrollGate;
import 'package:chessever/screens/tour_detail/games_tour/providers/games_tour_provider.dart';

/// Surfaces currently scrolling. The eval gate stays closed while any of
/// them moves, so one pane going idle never reopens it under another.
final Set<Object> _evalGateHolders = <Object>{};

/// Closes [gameCardEvalScrollGate] for [owner] while it scrolls: a card that
/// mounts mid-fling reads only the local eval cache and does no Gamebase I/O.
void holdGameCardEvalScrollGate(Object owner) {
  _evalGateHolders.add(owner);
  gameCardEvalScrollGate = true;
}

/// Releases [owner]'s hold. Safe to call when it holds nothing.
void releaseGameCardEvalScrollGate(Object owner) {
  _evalGateHolders.remove(owner);
  gameCardEvalScrollGate = _evalGateHolders.isNotEmpty;
}

@visibleForTesting
int get debugGameCardEvalGateHolderCount => _evalGateHolders.length;

/// Coalesces high-frequency scroll pings into at most one active [Timer] per
/// idle window instead of calling `Timer.cancel()` + `Timer(...)` (which
/// crosses JS interop `clearTimeout`/`setTimeout` on Web) on every scroll
/// pixel.
class ScrollIdleTimer {
  ScrollIdleTimer(this.delay, this.onIdle);

  final Duration delay;
  final VoidCallback onIdle;

  Timer? _timer;
  bool _dirty = false;

  bool get isActive => _timer != null;

  void ping() {
    if (_timer != null) {
      _dirty = true;
      return;
    }
    _dirty = false;
    _timer = Timer(delay, _onTick);
  }

  void _onTick() {
    if (_dirty) {
      _dirty = false;
      _timer = Timer(delay, _onTick);
      return;
    }
    _timer = null;
    onIdle();
  }

  void cancel() {
    _timer?.cancel();
    _timer = null;
    _dirty = false;
  }
}

/// Pauses live game cards and closes the eval gate while a card surface
/// scrolls, then resumes [scrollIdleDelay] after the last scroll event.
///
/// Call [markLiveCardsScrolling] from the scroll controller's listener (or a
/// scroll notification). Cards then stop streaming, skip Stockfish and skip
/// remote eval reads until the list settles, which keeps every fling frame
/// free for layout and paint.
mixin LiveCardsScrollPause<T extends ConsumerStatefulWidget>
    on ConsumerState<T> {
  /// Pause reason in [liveGameCardsPauseReasonsProvider]; unique per surface.
  String get liveCardsPauseReason;

  Duration get scrollIdleDelay => const Duration(milliseconds: 180);

  late final ScrollIdleTimer _liveCardsIdleTimer = ScrollIdleTimer(
    scrollIdleDelay,
    _markLiveCardsIdle,
  );
  bool _liveCardsPausedForScroll = false;

  // Read once in initState: dispose() releases the pause and `ref` throws
  // there (CHESSEVER-24Q).
  late final StateController<Set<String>> _liveCardsPauseReasons;

  @override
  void initState() {
    super.initState();
    _liveCardsPauseReasons = ref.read(
      liveGameCardsPauseReasonsProvider.notifier,
    );
  }

  @override
  void dispose() {
    _liveCardsIdleTimer.cancel();
    releaseGameCardEvalScrollGate(this);
    final controller = _liveCardsPauseReasons;
    if (_liveCardsPausedForScroll) {
      _liveCardsPausedForScroll = false;
      // Unmounts can happen during tree finalization, when providers must
      // not be written synchronously.
      scheduleMicrotask(() {
        if (controller.mounted) {
          setLiveGameCardsPausedWithNotifier(
            controller,
            reason: liveCardsPauseReason,
            paused: false,
          );
        }
      });
    }
    super.dispose();
  }

  void markLiveCardsScrolling() {
    _setPaused(true);
    holdGameCardEvalScrollGate(this);
    _liveCardsIdleTimer.ping();
  }

  void _markLiveCardsIdle() {
    if (!mounted) return;
    releaseGameCardEvalScrollGate(this);
    _setPaused(false);
  }

  void _setPaused(bool paused) {
    if (_liveCardsPausedForScroll == paused) return;
    _liveCardsPausedForScroll = paused;
    setLiveGameCardsPausedWithNotifier(
      _liveCardsPauseReasons,
      reason: liveCardsPauseReason,
      paused: paused,
    );
  }
}
